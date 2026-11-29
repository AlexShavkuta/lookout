import AppKit
import LookoutCore
import SwiftUI

/// Renders overlay states to PNG for the design critique loop.
@MainActor
enum PreviewRenderer {
    static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let permission = AgentEvent(source: .claude, kind: .needsPermission, hookEvent: "PermissionRequest", sessionID: "a",
                                    cwd: "/dev/payments-api", toolName: "Bash", toolDetail: "npm run migrate -- --env staging")
        let finished = AgentEvent(source: .cursor, kind: .finished, hookEvent: "stop", sessionID: "b", cwd: "/dev/marketing-site")
        let failed = AgentEvent(source: .codex, kind: .failed, hookEvent: "StopFailure", sessionID: "c", cwd: "/dev/ingest-worker",
                                message: "API rate limit reached, retry in 60 s")
        let waiting = AgentEvent(source: .claude, kind: .needsInput, hookEvent: "Notification", sessionID: "d", cwd: "/dev/web-app",
                                 message: "Claude is waiting for your input")
        let longCmd = AgentEvent(source: .claude, kind: .needsPermission, hookEvent: "PermissionRequest", sessionID: "e",
                                 cwd: "/dev/a-really-long-monorepo-package-name-for-testing",
                                 toolName: "Bash", toolDetail: "docker compose -f infra/docker-compose.staging.yml run --rm migrate npx prisma migrate deploy")

        let cases: [(String, OverlayModel)] = [
            ("permission", .init(utterance: Phrasing.utterance(for: permission), urgency: .blocking, count: 1, detailIsCode: true)),
            ("batch", .init(utterance: Phrasing.batch([permission, waiting, finished]), urgency: .blocking, count: 3)),
            ("finished", .init(utterance: Phrasing.utterance(for: finished), urgency: .info, count: 1)),
            ("error", .init(utterance: Phrasing.utterance(for: failed), urgency: .error, count: 1)),
            ("long", .init(utterance: Phrasing.utterance(for: longCmd), urgency: .blocking, count: 1, detailIsCode: true)),
            ("confirmation", .init(utterance: Phrasing.utterance(for: finished), urgency: .info, count: 1,
                                   detailIsCode: false, confirmation: "Muted finished alerts in marketing-site until tomorrow 18:42")),
        ]
        for (name, model) in cases {
            for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                    let state = OverlayState()
                    state.model = model
                    // A desktop-like backdrop so contrast and the shadow are judged in context.
                    let view = OverlayView(state: state)
                        .padding(24)
                        .background(Color(nsColor: scheme == "dark" ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)))
                        .environment(\.colorScheme, scheme == "dark" ? .dark : .light)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 2
                    if let cg = renderer.cgImage {
                        let rep = NSBitmapImageRep(cgImage: cg)
                        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name)-\(scheme).png"))
                    }
                }
            }
        }
    }
}
