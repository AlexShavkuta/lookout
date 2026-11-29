import AppKit
import CoreGraphics
import LookoutCore

/// Builds a `UserContext` snapshot. Everything here works without Screen Recording or
/// Accessibility permission.
@MainActor
enum ContextSensor {
    static func snapshot(paused: Bool) -> UserContext {
        let front = NSWorkspace.shared.frontmostApplication
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        return UserContext(
            frontmostPID: front?.processIdentifier,
            frontmostBundleID: front?.bundleIdentifier,
            idleSeconds: idle,
            audio: AudioMonitor.current(),
            paused: paused,
            screenLocked: isScreenLocked(frontBundle: front?.bundleIdentifier)
        )
    }

    static func isScreenLocked(frontBundle: String?) -> Bool {
        if frontBundle == "com.apple.loginwindow" { return true }
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) == true || (session["kCGSSessionOnConsoleKey"] as? Bool) == false
    }

    /// The screen the user is working on: where the mouse is. Without Screen Recording we cannot
    /// read window positions, and the cursor is the research's recommended proxy anyway.
    static func attendedScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Brings the agent's app forward when the user clicks an alert.
    static func focus(_ host: HostApp?) {
        guard let host else { return }
        if let pid = host.pid, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        } else if let bundle = host.bundleID,
                  let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
            app.activate()
        }
    }
}
