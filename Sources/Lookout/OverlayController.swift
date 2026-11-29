import AppKit
import SwiftUI

/// A borderless, non-activating panel in the top-right corner of the screen the user is on.
/// It floats over full-screen apps and every Space, and clicking it never takes keyboard focus
/// away from the app you are typing in.
@MainActor
final class OverlayController {
    let state = OverlayState()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ model: OverlayModel, autoHideAfter seconds: TimeInterval?) {
        let panel = panel ?? makePanel()
        self.panel = panel
        state.model = model
        position(panel)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
                panel.animator().alphaValue = 1
            }
        }
        scheduleHide(after: seconds)
    }

    func hide() {
        hideTask?.cancel()
        guard let panel, panel.isVisible else { state.model = nil; return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                self?.panel?.orderOut(nil)
                self?.state.model = nil
            }
        })
    }

    var isShowing: Bool { panel?.isVisible == true && state.model != nil }

    private func scheduleHide(after seconds: TimeInterval?) {
        hideTask?.cancel()
        guard let seconds else { return }
        hideTask = Task { [weak self] in
            var remaining = seconds
            while remaining > 0 {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                // Hovering pauses the countdown so the user can read and act.
                if self?.state.hovering != true { remaining -= 0.25 }
            }
            self?.hide()
        }
    }

    private func position(_ panel: NSPanel) {
        let screen = ContextSensor.attendedScreen()
        panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.contentView?.fittingSize ?? NSSize(width: Theme.cardWidth + 24, height: 100)
        let visible = screen.visibleFrame
        let origin = NSPoint(x: visible.maxX - size.width - 4, y: visible.maxY - size.height - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false  // the card draws its own single shadow
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        let host = NSHostingView(rootView: OverlayView(state: state))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        return panel
    }

    /// Re-fit the panel when the content changes size (e.g. card → confirmation row).
    func relayout() {
        guard let panel, panel.isVisible else { return }
        position(panel)
    }
}
