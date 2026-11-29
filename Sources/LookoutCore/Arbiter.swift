import Foundation

/// How an alert reaches the user.
public enum Delivery: String, Codable, Sendable {
    /// Overlay text on the screen the user is on.
    case overlay
    /// Overlay plus a spoken sentence.
    case voice
    /// Only the menu-bar count changes.
    case ambient
}

/// What the arbiter decided for one event or timer tick. Every decision is logged with its reason.
public struct Decision: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        /// Show (and maybe speak) these events as one alert.
        case deliver(Delivery, [AgentEvent.ID])
        /// Alerts for these entity keys are no longer relevant: hide them.
        case resolve([String])
        /// Do nothing visible.
        case drop
    }

    public var action: Action
    public var reason: String
    public var utterance: Utterance?

    public static func drop(_ reason: String) -> Decision { Decision(action: .drop, reason: reason, utterance: nil) }
}

/// Tunable knobs. Defaults follow the research: few interruptions, voice only when it is welcome.
public struct ArbiterSettings: Sendable {
    /// Non-blocking alerts (finished, failed) allowed per rolling hour before going ambient.
    public var hourlyBudget = 6
    /// Speak out loud on speakers, not only headphones, when volume is up.
    public var voiceOnSpeakers = true
    /// Speak "finished" alerts only if the user has been idle this long (probably looking elsewhere).
    public var speakFinishedAfterIdle: Double = 120
    /// Re-alert by voice if a blocking alert is still unresolved after this long.
    public var escalateAfter: TimeInterval = 180
    /// An alert held back because the user was in the agent's app is delivered once they leave and it is this old.
    public var heldDeliverAfter: TimeInterval = 20
    /// Window in which repeated events for the same agent are merged.
    public var dedupeWindow: TimeInterval = 120

    public init() {}
}

/// The only component allowed to interrupt the user. Pure logic: give it events, context and time.
public struct Arbiter: Sendable {
    public struct Pending: Sendable {
        public var event: AgentEvent
        /// Nil while held back (user was in the agent's app, or in a call).
        public var deliveredAt: Date?
        public var delivery: Delivery?
        public var escalated = false
        /// Held because of a call or a locked screen; delivered when that ends.
        public var heldForCall = false
    }

    public var settings: ArbiterSettings
    public private(set) var pending: [String: Pending] = [:]
    public private(set) var interruptions: [Date] = []
    public var rules: [SuppressionRule]

    public init(settings: ArbiterSettings = ArbiterSettings(), rules: [SuppressionRule] = []) {
        self.settings = settings
        self.rules = rules
    }

    /// Alerts the user has not dealt with yet, oldest first. Drives the menu-bar count.
    public var open: [AgentEvent] {
        pending.values.map(\.event).sorted { $0.receivedAt < $1.receivedAt }
    }

    // MARK: Events

    public mutating func handle(_ event: AgentEvent, context: UserContext, now: Date = Date()) -> Decision {
        if event.kind == .activity { return resolve(by: event) }
        if event.kind == .ignored { return .drop("not an alert (\(event.hookEvent))") }
        if context.paused { return .drop("paused") }
        if rules.contains(where: { $0.matches(event, now: now) }) { return .drop("muted by a rule") }

        if var existing = pending[event.entityKey],
           now.timeIntervalSince(existing.event.receivedAt) < settings.dedupeWindow,
           priority(existing.event.kind) >= priority(event.kind) {
            // Same agent, same situation (e.g. PermissionRequest followed by its Notification).
            // Keep the richer details, do not alert twice.
            existing.event.toolName = existing.event.toolName ?? event.toolName
            existing.event.toolDetail = existing.event.toolDetail ?? event.toolDetail
            existing.event.message = existing.event.message ?? event.message
            pending[event.entityKey] = existing
            return .drop("duplicate of an open alert")
        }

        var entry = Pending(event: event)
        if context.isLooking(at: event.host) {
            if event.kind.isBlocking { pending[event.entityKey] = entry } else { pending[event.entityKey] = nil }
            return .drop("already in \(event.host?.name ?? "the agent's app")")
        }
        if context.unavailable {
            entry.heldForCall = true
            pending[event.entityKey] = entry
            let why = context.screenLocked ? "screen locked; holding until unlock" : "in a call; holding until it ends"
            return Decision(action: .deliver(.ambient, [event.id]), reason: why, utterance: nil)
        }
        if !event.kind.isBlocking, budgetUsed(now: now) >= settings.hourlyBudget {
            pending[event.entityKey] = nil
            return Decision(action: .deliver(.ambient, [event.id]), reason: "hourly budget used", utterance: nil)
        }

        pending[event.entityKey] = entry
        return deliver([event.entityKey], context: context, now: now, reason: "new \(event.kind.rawValue)")
    }

    /// Feedback on an alert. Returns the rule it created, if any.
    public mutating func feedback(_ feedback: Feedback, on event: AgentEvent, now: Date = Date()) -> SuppressionRule? {
        if feedback != .opened || !event.kind.isBlocking { pending[event.entityKey] = nil }
        guard let rule = feedback.rule(for: event, now: now) else { return nil }
        rules.append(rule)
        pending = pending.filter { !rule.matches($0.value.event, now: now) }
        return rule
    }

    public mutating func dismissAll() { pending.removeAll() }

    // MARK: Timer

    /// Called every few seconds: delivers held alerts and escalates ignored blocking ones.
    public mutating func tick(context: UserContext, now: Date = Date()) -> [Decision] {
        rules.removeAll { $0.isExpired(now: now) }
        if context.paused { return [] }
        var decisions: [Decision] = []

        // Finished alerts that were shown are done after a while.
        let stale = pending.filter { $0.value.event.kind == .finished && ($0.value.deliveredAt.map { now.timeIntervalSince($0) > 600 } ?? false) }
        if !stale.isEmpty {
            stale.keys.forEach { pending[$0] = nil }
            decisions.append(Decision(action: .resolve(Array(stale.keys)), reason: "finished alert expired", utterance: nil))
        }

        // Held alerts become deliverable when the call ends or the user leaves the agent's app.
        if !context.unavailable {
            let ready = pending.filter { key, p in
                guard p.deliveredAt == nil else { return false }
                if p.heldForCall { return true }
                return !context.isLooking(at: p.event.host) && now.timeIntervalSince(p.event.receivedAt) >= settings.heldDeliverAfter
            }.keys
            if !ready.isEmpty {
                decisions.append(deliver(Array(ready), context: context, now: now, reason: "held alert, user is free now"))
            }
        }

        // One voice reminder for blocking alerts nobody reacted to.
        if !context.unavailable, context.audio.canSpeak(onSpeakers: settings.voiceOnSpeakers) {
            let overdue = pending.filter { _, p in
                guard p.event.kind.isBlocking, !p.escalated, p.delivery == .overlay, let at = p.deliveredAt else { return false }
                return now.timeIntervalSince(at) >= settings.escalateAfter && !context.isLooking(at: p.event.host)
            }.keys
            if !overdue.isEmpty {
                overdue.forEach { pending[$0]?.escalated = true }
                let events = overdue.compactMap { pending[$0]?.event }
                var u = Phrasing.batch(events)
                u.spoken = "Still waiting: " + u.spoken.prefix(1).lowercased() + u.spoken.dropFirst()
                decisions.append(Decision(action: .deliver(.voice, events.map(\.id)), reason: "unanswered for \(Int(settings.escalateAfter / 60)) min", utterance: u))
                interruptions.append(now)
            }
        }
        return decisions
    }

    // MARK: Helpers

    private mutating func deliver(_ keys: [String], context: UserContext, now: Date, reason: String) -> Decision {
        // Fold in other blocking alerts that are already on screen, so the user sees one combined message.
        let alsoOpen = pending.filter { k, p in !keys.contains(k) && p.event.kind.isBlocking && p.deliveredAt != nil }.keys
        let allKeys = keys + alsoOpen.sorted()
        let events = allKeys.compactMap { pending[$0]?.event }.sorted { $0.receivedAt < $1.receivedAt }
        guard !events.isEmpty else { return .drop("nothing to deliver") }

        let anyBlocking = events.contains { $0.kind.isBlocking }
        let canSpeak = context.audio.canSpeak(onSpeakers: settings.voiceOnSpeakers) && !context.unavailable
        let wantsVoice = anyBlocking || context.idleSeconds >= settings.speakFinishedAfterIdle
        let delivery: Delivery = canSpeak && wantsVoice ? .voice : .overlay

        for k in keys {
            pending[k]?.deliveredAt = now
            pending[k]?.delivery = delivery
            pending[k]?.heldForCall = false
        }
        interruptions.append(now)
        let why = delivery == .voice ? "\(reason); voice allowed" : "\(reason); \(canSpeak ? "text only for this kind" : "voice not allowed now")"
        return Decision(action: .deliver(delivery, events.map(\.id)), reason: why, utterance: Phrasing.batch(events))
    }

    private mutating func resolve(by event: AgentEvent) -> Decision {
        guard let p = pending[event.entityKey] else { return .drop("activity") }
        // A tool finishing only answers a permission request for that same tool;
        // parallel tools must not clear it.
        if event.hookEvent.hasPrefix("PostToolUse"), p.event.kind == .needsPermission,
           let wanted = p.event.toolName, let got = event.toolName, wanted != got {
            return .drop("activity on another tool")
        }
        pending[event.entityKey] = nil
        return Decision(action: .resolve([event.entityKey]), reason: "agent is working again", utterance: nil)
    }

    private func budgetUsed(now: Date) -> Int {
        interruptions.filter { now.timeIntervalSince($0) < 3600 }.count
    }

    private func priority(_ kind: EventKind) -> Int {
        switch kind {
        case .needsPermission: 3
        case .needsInput, .failed: 2
        case .finished: 1
        case .activity, .ignored: 0
        }
    }

    /// Lets the app trim the interruption log so it does not grow forever.
    public mutating func pruneHistory(now: Date = Date()) {
        interruptions.removeAll { now.timeIntervalSince($0) > 3600 }
    }
}
