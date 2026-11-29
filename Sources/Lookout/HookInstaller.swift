import Foundation

/// Adds Lookout's hooks to the user-level Claude Code, Codex and Cursor configs, next to any
/// existing hooks (e.g. Orca's). Idempotent, backs up each file once, and removable.
enum HookInstaller {
    static let marker = "lookout-hook"

    struct Target {
        let name: String
        let path: URL
    }

    /// LOOKOUT_CONFIG_HOME points the installer at a copy of the configs, for testing.
    static var home: URL {
        ProcessInfo.processInfo.environment["LOOKOUT_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
    }
    static var targets: [Target] {
        [
            Target(name: "Claude Code", path: home.appendingPathComponent(".claude/settings.json")),
            Target(name: "Codex", path: home.appendingPathComponent(".codex/hooks.json")),
            Target(name: "Cursor", path: home.appendingPathComponent(".cursor/hooks.json")),
        ]
    }

    static func command(shim: URL, source: String, event: String? = nil) -> String {
        "'\(shim.path)' \(source)" + (event.map { " \($0)" } ?? "")
    }

    /// Returns a human-readable report per file.
    static func install(shim: URL) -> [String] {
        var report: [String] = []
        report.append(edit(targets[0]) { root in
            var hooks = root["hooks"] as? [String: Any] ?? [:]
            for event in ["Notification", "PermissionRequest", "Stop", "StopFailure", "UserPromptSubmit", "PostToolUse"] {
                hooks[event] = addNested(hooks[event], command: command(shim: shim, source: "claude"))
            }
            root["hooks"] = hooks
        })
        report.append(edit(targets[1]) { root in
            // Codex's hooks.json keeps events at the top level.
            for event in ["PermissionRequest", "Stop", "UserPromptSubmit", "PostToolUse", "Interrupt"] {
                root[event] = addNested(root[event], command: command(shim: shim, source: "codex"))
            }
        })
        report.append(edit(targets[2]) { root in
            var hooks = root["hooks"] as? [String: Any] ?? [:]
            for event in ["stop", "beforeSubmitPrompt", "afterAgentResponse"] {
                var list = hooks[event] as? [[String: Any]] ?? []
                list.removeAll { ($0["command"] as? String)?.contains(marker) == true }
                list.append(["command": command(shim: shim, source: "cursor", event: event), "timeout": 5])
                hooks[event] = list
            }
            root["hooks"] = hooks
            if root["version"] == nil { root["version"] = 1 }
        })
        return report
    }

    static func uninstall() -> [String] {
        targets.map { target in
            edit(target) { root in
                func strip(_ dict: inout [String: Any]) {
                    for (event, value) in dict {
                        guard var list = value as? [[String: Any]] else { continue }
                        list = list.compactMap { entry in
                            if (entry["command"] as? String)?.contains(marker) == true { return nil }
                            guard var inner = entry["hooks"] as? [[String: Any]] else { return entry }
                            inner.removeAll { ($0["command"] as? String)?.contains(marker) == true }
                            if inner.isEmpty { return nil }
                            var e = entry
                            e["hooks"] = inner
                            return e
                        }
                        dict[event] = list.isEmpty ? nil : list
                    }
                }
                if var hooks = root["hooks"] as? [String: Any] {
                    strip(&hooks)
                    root["hooks"] = hooks
                }
                strip(&root)
            }
        }
    }

    static func isInstalled() -> Bool {
        targets.allSatisfy { (try? String(contentsOf: $0.path, encoding: .utf8))?.contains(marker) == true }
    }

    /// Claude Code / Codex format: [{ "hooks": [{ "type": "command", "command": ..., "timeout": 5 }] }]
    private static func addNested(_ existing: Any?, command: String) -> [[String: Any]] {
        var list = existing as? [[String: Any]] ?? []
        list.removeAll { entry in
            (entry["hooks"] as? [[String: Any]])?.contains { ($0["command"] as? String)?.contains(marker) == true } == true
        }
        list.append(["hooks": [["type": "command", "command": command, "timeout": 5]]])
        return list
    }

    private static func edit(_ target: Target, _ change: (inout [String: Any]) -> Void) -> String {
        let fm = FileManager.default
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: target.path) {
            guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return "\(target.name): skipped, \(target.path.path) is not valid JSON"
            }
            root = parsed
            let backup = target.path.appendingPathExtension("before-lookout")
            if !fm.fileExists(atPath: backup.path) { try? fm.copyItem(at: target.path, to: backup) }
        }
        change(&root)
        do {
            try fm.createDirectory(at: target.path.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .withoutEscapingSlashes])
            try data.write(to: target.path, options: .atomic)
            return "\(target.name): updated \(target.path.path)"
        } catch {
            return "\(target.name): failed, \(error.localizedDescription)"
        }
    }
}
