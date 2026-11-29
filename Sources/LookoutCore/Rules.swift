import Foundation

/// A "don't tell me about this" rule created from feedback. Nil fields match anything.
public struct SuppressionRule: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var source: AgentSource?
    public var project: String?
    public var kind: EventKind?
    /// Nil means until removed.
    public var until: Date?
    public var createdAt: Date

    public init(id: UUID = UUID(), source: AgentSource? = nil, project: String? = nil,
                kind: EventKind? = nil, until: Date? = nil, createdAt: Date = Date()) {
        self.id = id
        self.source = source
        self.project = project
        self.kind = kind
        self.until = until
        self.createdAt = createdAt
    }

    public func matches(_ event: AgentEvent, now: Date) -> Bool {
        if let until, until <= now { return false }
        if let source, source != event.source { return false }
        if let project, project != event.project { return false }
        if let kind, kind != event.kind { return false }
        return true
    }

    public func isExpired(now: Date) -> Bool { until.map { $0 <= now } ?? false }

    /// Plain-language label for menus and undo chips.
    public var label: String {
        var parts: [String] = []
        parts.append(kind.map(Phrasing.kindLabel) ?? "all alerts")
        if let project { parts.append("in \(project)") }
        else if let source { parts.append("from \(source.displayName)") }
        var text = parts.joined(separator: " ")
        if let until {
            let f = DateFormatter()
            f.dateStyle = .none
            f.timeStyle = .short
            text += Calendar.current.isDateInToday(until) ? " until \(f.string(from: until))" : " until tomorrow \(f.string(from: until))"
        }
        return text
    }
}

/// Explicit feedback the user can give on an alert.
public enum Feedback: String, Codable, Sendable {
    /// Hide it. Logged as a timing signal, creates no rule.
    case dismiss
    /// Same kind of alert, same project: quiet for 24 hours.
    case lessLikeThis
    /// Nothing from this project until the rule is removed.
    case muteProject
    /// The user went to the agent from the alert. Positive signal.
    case opened

    public func rule(for event: AgentEvent, now: Date = Date()) -> SuppressionRule? {
        switch self {
        case .dismiss, .opened: nil
        case .lessLikeThis:
            SuppressionRule(source: event.source, project: event.project, kind: event.kind,
                            until: now.addingTimeInterval(24 * 3600), createdAt: now)
        case .muteProject:
            SuppressionRule(project: event.project, createdAt: now)
        }
    }
}
