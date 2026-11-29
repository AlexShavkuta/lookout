// lookout-hook <source> [event]
//
// Called by Claude Code / Codex / Cursor hooks. Reads the hook JSON on stdin, adds which GUI app
// hosts the agent (so Lookout can stay quiet when you are already in it), POSTs it to the
// Lookout app on localhost and exits 0. It never blocks or fails the agent: if Lookout is not
// running, the POST fails fast and the hook still succeeds.
import AppKit
import Darwin
import Foundation

let args = CommandLine.arguments.dropFirst()
let source = args.first ?? "unknown"
let event = args.dropFirst().first

// Neutral responses so agents that read hook output keep going unchanged.
func neutralResponse() -> String? {
    guard source == "cursor" else { return nil }
    return event == "beforeSubmitPrompt" ? #"{"continue":true}"# : "{}"
}

func finish() -> Never {
    if let r = neutralResponse() { print(r) }
    exit(0)
}

let input = FileHandle.standardInput.readDataToEndOfFile().prefix(512 * 1024)
let payload = (try? JSONSerialization.jsonObject(with: input)) ?? [String: Any]()

func parentPID(of pid: pid_t) -> pid_t? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    let ppid = pid_t(info.pbi_ppid)
    return ppid > 1 ? ppid : nil
}

/// Walk up from this process to the first regular GUI app: Terminal, iTerm, Ghostty, Cursor, ...
func hostApp() -> [String: Any]? {
    var pid: pid_t? = getppid()
    var hops = 0
    while let p = pid, hops < 40 {
        if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular {
            var host: [String: Any] = ["pid": Int(p)]
            if let b = app.bundleIdentifier { host["bundleID"] = b }
            if let n = app.localizedName { host["name"] = n }
            return host
        }
        pid = parentPID(of: p)
        hops += 1
    }
    return nil
}

let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Lookout")
guard let token = try? String(contentsOf: support.appendingPathComponent("token"), encoding: .utf8)
    .trimmingCharacters(in: .whitespacesAndNewlines),
    let portString = try? String(contentsOf: support.appendingPathComponent("port"), encoding: .utf8)
    .trimmingCharacters(in: .whitespacesAndNewlines),
    let port = Int(portString)
else { finish() }

var envelope: [String: Any] = ["source": source, "payload": payload]
if let event { envelope["event"] = event }
if let host = hostApp() { envelope["host"] = host }
guard let body = try? JSONSerialization.data(withJSONObject: envelope) else { finish() }

var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/hook")!, timeoutInterval: 1.5)
request.httpMethod = "POST"
request.setValue("application/json", forHTTPHeaderField: "Content-Type")
request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
request.httpBody = body

let done = DispatchSemaphore(value: 0)
URLSession.shared.dataTask(with: request) { _, _, _ in done.signal() }.resume()
_ = done.wait(timeout: .now() + 2)
finish()
