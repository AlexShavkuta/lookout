import Foundation

/// What gets shown and said. Templates only in the MVP: predictable, short, no model call.
public struct Utterance: Sendable, Equatable {
    /// Bold first line of the overlay.
    public var title: String
    /// Second line, e.g. the command waiting for approval.
    public var detail: String?
    /// The sentence spoken aloud. Shorter than the text, no paths or commands.
    public var spoken: String
}

public enum Phrasing {
    public static func kindLabel(_ kind: EventKind) -> String {
        switch kind {
        case .needsPermission: "approval requests"
        case .needsInput: "waiting alerts"
        case .finished: "finished alerts"
        case .failed: "error alerts"
        case .activity, .ignored: "activity"
        }
    }

    public static func utterance(for event: AgentEvent) -> Utterance {
        let agent = event.source.displayName
        let project = event.project
        switch event.kind {
        case .needsPermission:
            let detail = [event.toolName, event.toolDetail].compactMap { $0 }.joined(separator: " · ")
            return Utterance(
                title: "\(agent) needs approval in \(project)",
                detail: detail.isEmpty ? event.message : detail,
                spoken: "\(agent) needs your approval in \(spoken(project))."
            )
        case .needsInput:
            return Utterance(
                title: "\(agent) is waiting in \(project)",
                detail: event.message,
                spoken: "\(agent) is waiting for you in \(spoken(project))."
            )
        case .finished:
            return Utterance(
                title: "\(agent) finished in \(project)",
                detail: nil,
                spoken: "\(agent) finished in \(spoken(project))."
            )
        case .failed:
            return Utterance(
                title: "\(agent) stopped with an error in \(project)",
                detail: event.message,
                spoken: "\(agent) hit an error in \(spoken(project))."
            )
        case .activity, .ignored:
            return Utterance(title: "\(agent) in \(project)", detail: nil, spoken: "")
        }
    }

    /// One message for several agents waiting at once, instead of a burst of alerts.
    public static func batch(_ events: [AgentEvent]) -> Utterance {
        guard events.count > 1 else { return utterance(for: events[0]) }
        let projects = orderedUnique(events.map(\.project))
        let list = projects.count <= 3
            ? projects.joined(separator: ", ")
            : projects.prefix(2).joined(separator: ", ") + " and \(projects.count - 2) more"
        return Utterance(
            title: "\(events.count) agents need you",
            detail: list,
            spoken: "\(events.count) agents need you: \(projects.prefix(3).map(spoken).joined(separator: ", "))."
        )
    }

    /// "payments-api" reads better aloud as "payments api".
    static func spoken(_ project: String) -> String {
        project.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
    }

    static func orderedUnique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}
