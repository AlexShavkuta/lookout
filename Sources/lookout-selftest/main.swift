import Foundation
@testable import LookoutCore

// Minimal test harness: the Command Line Tools ship without a working test runner.
nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var current = ""
func expect(_ ok: Bool, file: StaticString = #file, line: UInt = #line) {
    if !ok { failures += 1; print("  ✗ \(current) failed at line \(line)") }
}
struct RequireError: Error {}
func require<T>(_ v: T?, line: UInt = #line) throws -> T {
    guard let v else { failures += 1; print("  ✗ \(current) require failed at line \(line)"); throw RequireError() }
    return v
}


private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let terminal = HostApp(pid: 500, bundleID: "com.mitchellh.ghostty", name: "Ghostty")

private func event(_ kind: EventKind, session: String = "s1", hook: String = "Notification",
                   tool: String? = nil, at: Date = t0, host: HostApp? = terminal) -> AgentEvent {
    AgentEvent(source: .claude, kind: kind, hookEvent: hook, sessionID: session,
               cwd: "/Users/me/dev/payments-api", toolName: tool, host: host, receivedAt: at)
}

private let away = UserContext(frontmostPID: 900, frontmostBundleID: "com.apple.Safari", idleSeconds: 2)
private let headphones = AudioState(outputIsHeadphones: true, outputName: "AirPods", volume: 0.5)
private let speakersMuted = AudioState(outputIsHeadphones: false, outputName: "MacBook Speakers", volume: 0.5, muted: true)

private func delivery(_ d: Decision) -> Delivery? {
    if case .deliver(let x, _) = d.action { return x }
    return nil
}

func permissionWithHeadphonesIsSpoken() {
    var a = Arbiter()
    var ctx = away; ctx.audio = headphones
    let d = a.handle(event(.needsPermission, tool: "Bash"), context: ctx, now: t0)
    expect(delivery(d) == .voice)
    expect(d.utterance?.title == "Claude needs approval in payments-api")
}

func mutedAudioFallsBackToText() {
    var a = Arbiter()
    var ctx = away; ctx.audio = speakersMuted
    expect(delivery(a.handle(event(.needsPermission), context: ctx, now: t0)) == .overlay)
}

func speakersRespectSetting() {
    var settings = ArbiterSettings(); settings.voiceOnSpeakers = false
    var a = Arbiter(settings: settings)
    var ctx = away; ctx.audio = AudioState(outputIsHeadphones: false, volume: 0.6)
    expect(delivery(a.handle(event(.needsPermission), context: ctx, now: t0)) == .overlay)
}

func quietWhenUserIsInTheAgentsApp() {
    var a = Arbiter()
    let ctx = UserContext(frontmostPID: 500, idleSeconds: 1, audio: headphones)
    let d = a.handle(event(.needsPermission), context: ctx, now: t0)
    expect(d.action == .drop)
    // Still open: if the user leaves without approving, it is delivered later.
    var later = away; later.audio = headphones
    let ticks = a.tick(context: later, now: t0.addingTimeInterval(30))
    expect(ticks.contains { delivery($0) == .voice })
}

func duplicatesMerge() {
    var a = Arbiter()
    _ = a.handle(event(.needsPermission, hook: "PermissionRequest", tool: "Bash"), context: away, now: t0)
    let d = a.handle(event(.needsPermission), context: away, now: t0.addingTimeInterval(1))
    expect(d.action == .drop)
    expect(a.open.count == 1)
}

func activityResolves() {
    var a = Arbiter()
    _ = a.handle(event(.needsPermission, tool: "Bash"), context: away, now: t0)
    let other = a.handle(event(.activity, hook: "PostToolUse", tool: "Read"), context: away, now: t0.addingTimeInterval(2))
    expect(other.action == .drop)
    let same = a.handle(event(.activity, hook: "PostToolUse", tool: "Bash"), context: away, now: t0.addingTimeInterval(3))
    expect(same.action == .resolve(["claude:s1"]))
    expect(a.open.isEmpty)
}

func callHoldsThenDelivers() {
    var a = Arbiter()
    var call = away; call.audio = AudioState(outputIsHeadphones: true, volume: 0.5, micInUse: true)
    expect(delivery(a.handle(event(.needsInput), context: call, now: t0)) == .ambient)
    var after = away; after.audio = headphones
    let ticks = a.tick(context: after, now: t0.addingTimeInterval(60))
    expect(ticks.contains { delivery($0) == .voice })
}

func lockedScreenHoldsUntilUnlock() {
    var a = Arbiter()
    var locked = away; locked.audio = headphones; locked.screenLocked = true
    expect(delivery(a.handle(event(.needsPermission), context: locked, now: t0)) == .ambient)
    expect(a.tick(context: locked, now: t0.addingTimeInterval(300)).isEmpty)
    var back = away; back.audio = headphones
    expect(a.tick(context: back, now: t0.addingTimeInterval(400)).contains { delivery($0) == .voice })
}

func budgetLimitsFinishedAlerts() {
    var settings = ArbiterSettings(); settings.hourlyBudget = 2
    var a = Arbiter(settings: settings)
    for i in 0..<2 {
        _ = a.handle(event(.finished, session: "s\(i)", hook: "Stop"), context: away, now: t0.addingTimeInterval(Double(i)))
    }
    let third = a.handle(event(.finished, session: "s9", hook: "Stop"), context: away, now: t0.addingTimeInterval(5))
    expect(delivery(third) == .ambient)
    // Blocking alerts ignore the budget.
    expect(delivery(a.handle(event(.needsPermission, session: "s10"), context: away, now: t0.addingTimeInterval(6))) != .ambient)
}

func lessLikeThisMutesForADay() {
    var a = Arbiter()
    let e = event(.finished, hook: "Stop")
    _ = a.handle(e, context: away, now: t0)
    let rule = a.feedback(.lessLikeThis, on: e, now: t0)
    expect(rule?.kind == .finished)
    let again = a.handle(event(.finished, session: "s2", hook: "Stop", at: t0.addingTimeInterval(60)), context: away, now: t0.addingTimeInterval(60))
    expect(again.reason == "muted by a rule")
    // Other kinds still come through.
    expect(delivery(a.handle(event(.needsPermission, session: "s3"), context: away, now: t0.addingTimeInterval(61))) != nil)
    // Expired after 24 h.
    _ = a.tick(context: away, now: t0.addingTimeInterval(25 * 3600))
    expect(a.rules.isEmpty)
}

func batchesSeveralWaitingAgents() {
    var a = Arbiter()
    _ = a.handle(event(.needsPermission, session: "a"), context: away, now: t0)
    var e2 = event(.needsInput, session: "b"); e2.cwd = "/x/web-app"
    let d = a.handle(e2, context: away, now: t0.addingTimeInterval(5))
    expect(d.utterance?.title == "2 agents need you")
}

func escalatesOnceByVoice() {
    var a = Arbiter()
    var noAudio = away; noAudio.audio = speakersMuted
    expect(delivery(a.handle(event(.needsPermission), context: noAudio, now: t0)) == .overlay)
    var ctx = away; ctx.audio = headphones
    let first = a.tick(context: ctx, now: t0.addingTimeInterval(200))
    expect(first.contains { delivery($0) == .voice })
    expect(a.tick(context: ctx, now: t0.addingTimeInterval(400)).allSatisfy { delivery($0) != .voice })
}

func normalizesClaudeNotification() throws {
    let json = #"{"source":"claude","host":{"pid":42,"name":"Ghostty"},"payload":{"hook_event_name":"Notification","notification_type":"permission_prompt","session_id":"abc","cwd":"/a/b/repo","message":"Claude needs your permission to use Bash"}}"#
    let env = try JSONDecoder().decode(HookEnvelope.self, from: Data(json.utf8))
    let e = try require(Normalizer.normalize(env))
    expect(e.kind == .needsPermission)
    expect(e.project == "repo")
    expect(e.host?.pid == 42)
}

func normalizesCursorStop() throws {
    let json = #"{"source":"cursor","event":"stop","payload":{"conversation_id":"c1","status":"completed","workspace_roots":["/w/site"]}}"#
    let e = try require(Normalizer.normalize(try JSONDecoder().decode(HookEnvelope.self, from: Data(json.utf8))))
    expect(e.kind == .finished)
    expect(e.project == "site")
    expect(e.sessionID == "c1")
}

let tests: [(String, () throws -> Void)] = [
    ("permissionWithHeadphonesIsSpoken", permissionWithHeadphonesIsSpoken),
    ("mutedAudioFallsBackToText", mutedAudioFallsBackToText),
    ("speakersRespectSetting", speakersRespectSetting),
    ("quietWhenUserIsInTheAgentsApp", quietWhenUserIsInTheAgentsApp),
    ("duplicatesMerge", duplicatesMerge),
    ("activityResolves", activityResolves),
    ("callHoldsThenDelivers", callHoldsThenDelivers),
    ("lockedScreenHoldsUntilUnlock", lockedScreenHoldsUntilUnlock),
    ("budgetLimitsFinishedAlerts", budgetLimitsFinishedAlerts),
    ("lessLikeThisMutesForADay", lessLikeThisMutesForADay),
    ("batchesSeveralWaitingAgents", batchesSeveralWaitingAgents),
    ("escalatesOnceByVoice", escalatesOnceByVoice),
    ("normalizesClaudeNotification", normalizesClaudeNotification),
    ("normalizesCursorStop", normalizesCursorStop),
]
for (name, t) in tests {
    current = name
    let before = failures
    do { try t() } catch { failures += 1; print("  ✗ \(name) threw \(error)") }
    if failures == before { print("  ✓ \(name)") }
}
print(failures == 0 ? "All \(tests.count) tests passed" : "\(failures) failure(s)")
exit(failures == 0 ? 0 : 1)
