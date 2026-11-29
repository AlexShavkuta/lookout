import Foundation
import SQLite3

/// Local SQLite log of every event, decision and piece of feedback, plus the user's rules.
/// This is what later phases learn from and what "why did you tell me this?" reads.
public final class Store: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "lookout.store")

    public init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            throw NSError(domain: "Store", code: 1, userInfo: [NSLocalizedDescriptionKey: "cannot open \(url.path)"])
        }
        exec("""
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS events(
          id TEXT PRIMARY KEY, at REAL, source TEXT, kind TEXT, hook_event TEXT,
          session TEXT, project TEXT, json TEXT);
        CREATE TABLE IF NOT EXISTS decisions(
          at REAL, event_ids TEXT, action TEXT, reason TEXT, title TEXT, spoken TEXT,
          idle REAL, frontmost TEXT, headphones INTEGER, mic_in_use INTEGER);
        CREATE TABLE IF NOT EXISTS feedback(at REAL, event_id TEXT, kind TEXT, seconds_after_delivery REAL);
        CREATE TABLE IF NOT EXISTS rules(id TEXT PRIMARY KEY, json TEXT);
        """)
    }

    deinit { sqlite3_close(db) }

    public func log(event: AgentEvent) {
        let json = (try? String(data: JSONEncoder().encode(event), encoding: .utf8)) ?? "{}"
        run("INSERT OR REPLACE INTO events VALUES(?,?,?,?,?,?,?,?)",
            [event.id.uuidString, event.receivedAt.timeIntervalSince1970, event.source.rawValue,
             event.kind.rawValue, event.hookEvent, event.sessionID, event.project, json])
    }

    public func log(decision: Decision, context: UserContext, at: Date = Date()) {
        let (action, ids): (String, [String]) = switch decision.action {
        case .deliver(let d, let ids): ("deliver:\(d.rawValue)", ids.map(\.uuidString))
        case .resolve(let keys): ("resolve", keys)
        case .drop: ("drop", [])
        }
        run("INSERT INTO decisions VALUES(?,?,?,?,?,?,?,?,?,?)",
            [at.timeIntervalSince1970, ids.joined(separator: ","), action, decision.reason,
             decision.utterance?.title ?? "", decision.utterance?.spoken ?? "", context.idleSeconds,
             context.frontmostBundleID ?? "", context.audio.outputIsHeadphones ? 1 : 0, context.audio.micInUse ? 1 : 0])
    }

    /// Log a decision about a specific event that was dropped (so drops are explainable too).
    public func log(drop reason: String, event: AgentEvent, context: UserContext) {
        run("INSERT INTO decisions VALUES(?,?,?,?,?,?,?,?,?,?)",
            [Date().timeIntervalSince1970, event.id.uuidString, "drop", reason, "", "", context.idleSeconds,
             context.frontmostBundleID ?? "", context.audio.outputIsHeadphones ? 1 : 0, context.audio.micInUse ? 1 : 0])
    }

    public func log(feedback: Feedback, eventID: UUID, secondsAfterDelivery: Double?) {
        run("INSERT INTO feedback VALUES(?,?,?,?)",
            [Date().timeIntervalSince1970, eventID.uuidString, feedback.rawValue, secondsAfterDelivery ?? -1])
    }

    public func save(rule: SuppressionRule) {
        let json = (try? String(data: JSONEncoder().encode(rule), encoding: .utf8)) ?? "{}"
        run("INSERT OR REPLACE INTO rules VALUES(?,?)", [rule.id.uuidString, json])
    }

    public func delete(rule id: UUID) { run("DELETE FROM rules WHERE id=?", [id.uuidString]) }

    public func loadRules() -> [SuppressionRule] {
        queue.sync {
            var out: [SuppressionRule] = []
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT json FROM rules", -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let c = sqlite3_column_text(stmt, 0),
                   let rule = try? JSONDecoder().decode(SuppressionRule.self, from: Data(String(cString: c).utf8)) {
                    out.append(rule)
                }
            }
            return out
        }
    }

    // MARK: SQLite plumbing

    private func exec(_ sql: String) {
        queue.sync { _ = sqlite3_exec(db, sql, nil, nil, nil) }
    }

    private func run(_ sql: String, _ values: [any Sendable]) {
        queue.async { [self] in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (i, v) in values.enumerated() {
                let idx = Int32(i + 1)
                switch v {
                case let s as String: sqlite3_bind_text(stmt, idx, s, -1, transient)
                case let d as Double: sqlite3_bind_double(stmt, idx, d)
                case let n as Int: sqlite3_bind_int64(stmt, idx, Int64(n))
                default: sqlite3_bind_null(stmt, idx)
                }
            }
            sqlite3_step(stmt)
        }
    }
}
