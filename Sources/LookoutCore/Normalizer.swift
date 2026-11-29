import Foundation

/// The JSON the `lookout-hook` shim POSTs to the app.
/// `payload` is the agent's hook input, untouched.
public struct HookEnvelope: Codable, Sendable {
    public var source: String
    /// Hook event name passed on the command line (Cursor) or nil to read it from the payload.
    public var event: String?
    public var host: HostApp?
    public var payload: JSONValue

    public init(source: String, event: String?, host: HostApp?, payload: JSONValue) {
        self.source = source
        self.event = event
        self.host = host
        self.payload = payload
    }
}

/// Turns agent-specific hook payloads into `AgentEvent`s.
/// Field names follow the Claude Code, Codex and Cursor hook docs; anything missing degrades
/// to a vaguer message rather than an error, because payload schemas drift between releases.
public enum Normalizer {
    public static func normalize(_ envelope: HookEnvelope, now: Date = Date()) -> AgentEvent? {
        guard let source = AgentSource(rawValue: envelope.source.lowercased()) else { return nil }
        let p = envelope.payload
        let hookEvent = envelope.event ?? p["hook_event_name"]?.string ?? "unknown"

        let sessionID = p["session_id"]?.string
            ?? p["conversation_id"]?.string
            ?? p["thread_id"]?.string
            ?? envelope.host?.pid.map { "pid-\($0)" }
            ?? "unknown"
        let cwd = p["cwd"]?.string ?? p["workspace_roots"]?.array?.first?.string
        let toolName = p["tool_name"]?.string
        let toolDetail = summarize(toolInput: p["tool_input"]) ?? p["command"]?.string.map { truncate($0) }

        let kind: EventKind
        switch source {
        case .claude, .codex, .test:
            kind = claudeLikeKind(hookEvent: hookEvent, payload: p)
        case .cursor:
            kind = cursorKind(hookEvent: hookEvent, payload: p)
        }

        return AgentEvent(
            source: source, kind: kind, hookEvent: hookEvent, sessionID: sessionID, cwd: cwd,
            message: p["message"]?.string, toolName: toolName, toolDetail: toolDetail,
            host: envelope.host, receivedAt: now
        )
    }

    static func claudeLikeKind(hookEvent: String, payload p: JSONValue) -> EventKind {
        switch hookEvent {
        case "Notification":
            switch p["notification_type"]?.string {
            case "permission_prompt": return .needsPermission
            case "idle_prompt", "agent_needs_input", "elicitation_dialog", "elicitation_url_dialog":
                return .needsInput
            case "agent_completed": return .finished
            case .some: return .ignored
            case .none:
                // Older payloads have only a message.
                let message = p["message"]?.string?.lowercased() ?? ""
                if message.contains("permission") { return .needsPermission }
                if message.contains("waiting") || message.contains("input") { return .needsInput }
                return .ignored
            }
        case "PermissionRequest": return .needsPermission
        case "Stop": return .finished
        case "StopFailure": return .failed
        case "UserPromptSubmit", "PostToolUse", "PostToolUseFailure", "Interrupt", "SessionEnd":
            return .activity
        default: return .ignored
        }
    }

    static func cursorKind(hookEvent: String, payload p: JSONValue) -> EventKind {
        switch hookEvent {
        case "stop":
            switch p["status"]?.string {
            case "error": return .failed
            case "aborted": return .activity  // the user stopped it, so they are already there
            default: return .finished
            }
        // Cursor has no "waiting for approval" hook; these only tell us it is working.
        case "beforeSubmitPrompt", "afterAgentResponse", "postToolUse", "afterShellExecution":
            return .activity
        default: return .ignored
        }
    }

    static func summarize(toolInput: JSONValue?) -> String? {
        guard let toolInput else { return nil }
        for key in ["command", "file_path", "path", "url", "pattern", "description"] {
            if let value = toolInput[key]?.string, !value.isEmpty { return truncate(value) }
        }
        return nil
    }

    static func truncate(_ s: String, to limit: Int = 80) -> String {
        let oneLine = s.replacingOccurrences(of: "\n", with: " ")
        return oneLine.count <= limit ? oneLine : String(oneLine.prefix(limit - 1)) + "…"
    }
}
