import Foundation

/// Which agent produced an event.
public enum AgentSource: String, Codable, Sendable, CaseIterable {
    case claude, codex, cursor, test

    public var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .test: "Lookout"
        }
    }
}

/// What the event means for the user.
public enum EventKind: String, Codable, Sendable {
    /// The agent is blocked on an approval (tool use, shell command).
    case needsPermission
    /// The agent is idle and waiting for the user's next message or an answer.
    case needsInput
    /// The agent finished its turn.
    case finished
    /// The agent's turn ended with an error.
    case failed
    /// The agent is working again (prompt submitted, tool ran). Resolves pending alerts.
    case activity
    /// Anything we do not act on.
    case ignored

    /// Kinds that block the agent until the user acts.
    public var isBlocking: Bool { self == .needsPermission || self == .needsInput }
}

/// The GUI app hosting the agent (terminal, Cursor, ...), found by the hook shim
/// by walking up the process tree.
public struct HostApp: Codable, Sendable, Equatable {
    public var pid: Int32?
    public var bundleID: String?
    public var name: String?

    public init(pid: Int32? = nil, bundleID: String? = nil, name: String? = nil) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
    }
}

/// One normalized agent event. Every source becomes this before the arbiter sees it.
public struct AgentEvent: Codable, Sendable, Identifiable {
    public var id: UUID
    public var source: AgentSource
    public var kind: EventKind
    /// Raw hook event name, e.g. "Notification", "PermissionRequest", "stop".
    public var hookEvent: String
    public var sessionID: String
    /// Working directory of the agent, if known.
    public var cwd: String?
    /// Agent-supplied text, e.g. "Claude needs your permission to use Bash".
    public var message: String?
    /// Tool the agent wants to use, for permission events.
    public var toolName: String?
    /// Short summary of the tool input (a command, a file path).
    public var toolDetail: String?
    public var host: HostApp?
    public var receivedAt: Date

    public init(
        id: UUID = UUID(), source: AgentSource, kind: EventKind, hookEvent: String,
        sessionID: String, cwd: String? = nil, message: String? = nil,
        toolName: String? = nil, toolDetail: String? = nil, host: HostApp? = nil,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.source = source
        self.kind = kind
        self.hookEvent = hookEvent
        self.sessionID = sessionID
        self.cwd = cwd
        self.message = message
        self.toolName = toolName
        self.toolDetail = toolDetail
        self.host = host
        self.receivedAt = receivedAt
    }

    /// Project name shown to the user: the last path component of the working directory.
    public var project: String {
        guard let cwd, !cwd.isEmpty else { return "unknown project" }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.isEmpty ? cwd : name
    }

    /// Key that identifies "the same thing" across sources and repeats.
    public var entityKey: String { "\(source.rawValue):\(sessionID)" }
}
