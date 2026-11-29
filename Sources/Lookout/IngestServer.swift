import Foundation
import Network

/// Localhost-only HTTP endpoint the hook shim POSTs to. Requires a per-install bearer token,
/// so other local processes and web pages cannot inject fake alerts.
final class IngestServer: @unchecked Sendable {
    private var listener: NWListener?
    private let token: String
    private let onEnvelope: @Sendable (Data) -> Void
    private let queue = DispatchQueue(label: "lookout.ingest")

    init(token: String, onEnvelope: @escaping @Sendable (Data) -> Void) {
        self.token = token
        self.onEnvelope = onEnvelope
    }

    /// Starts on the preferred port, falling back to the next free ones. Returns the port used.
    func start(preferredPort: UInt16) throws -> UInt16 {
        var lastError: Error?
        for port in preferredPort..<(preferredPort + 20) {
            do {
                let params = NWParameters.tcp
                params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
                params.allowLocalEndpointReuse = true
                let listener = try NWListener(using: params)
                listener.newConnectionHandler = { [weak self] in self?.handle($0) }
                let ready = DispatchSemaphore(value: 0)
                nonisolated(unsafe) var failed: Error?
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready: ready.signal()
                    case .failed(let e): failed = e; ready.signal()
                    default: break
                    }
                }
                listener.start(queue: queue)
                _ = ready.wait(timeout: .now() + 2)
                if let failed { listener.cancel(); throw failed }
                self.listener = listener
                return port
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "IngestServer", code: 1)
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.count > 1_000_000 { return self.respond(connection, status: "413 Payload Too Large") }

            if let request = Self.parse(buffer) {
                guard request.method == "POST", request.path == "/hook" else {
                    return self.respond(connection, status: "404 Not Found")
                }
                guard request.headers["authorization"] == "Bearer \(self.token)" else {
                    return self.respond(connection, status: "401 Unauthorized")
                }
                self.onEnvelope(request.body)
                return self.respond(connection, status: "204 No Content")
            }
            if isComplete || error != nil { connection.cancel(); return }
            self.receive(on: connection, buffer: buffer)
        }
    }

    private func respond(_ connection: NWConnection, status: String) {
        let response = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    struct Request {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
    }

    /// Returns a request once headers and the full body (per Content-Length) have arrived.
    static func parse(_ data: Data) -> Request? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let body = data[headerEnd.upperBound...]
        guard body.count >= length else { return nil }
        return Request(method: String(parts[0]), path: String(parts[1]), headers: headers, body: Data(body.prefix(length)))
    }
}
