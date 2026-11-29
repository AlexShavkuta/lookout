// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lookout",
    platforms: [.macOS(.v15)],
    targets: [
        // Pure logic: event model, normalizing hook payloads, the arbiter, rules, phrasing.
        // No AppKit, so it is fully unit-testable.
        .target(name: "LookoutCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        // The menu-bar app: ingest server, context sensors, overlay, voice, hotkeys.
        .executableTarget(name: "Lookout", dependencies: ["LookoutCore"]),
        // Tiny fire-and-forget CLI that agent hooks call. Always exits 0 and prints the
        // neutral response each agent expects, so it can never block an agent.
        .executableTarget(name: "lookout-hook"),
        // Unit tests for LookoutCore as a plain executable (`swift run lookout-selftest`),
        // because the Command Line Tools have no working XCTest/Swift Testing runner.
        .executableTarget(name: "lookout-selftest", dependencies: ["LookoutCore"],
                          swiftSettings: [.unsafeFlags(["-enable-testing"])]),
    ]
)
