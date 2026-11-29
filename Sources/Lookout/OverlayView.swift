import LookoutCore
import SwiftUI

/// What the overlay currently shows.
struct OverlayModel: Equatable {
    enum Urgency { case blocking, error, info }

    var utterance: Utterance
    var urgency: Urgency
    var count: Int
    /// Detail is a command or path (monospace) rather than prose.
    var detailIsCode = false
    /// Set right after feedback: the card collapses to a one-line confirmation with Undo.
    var confirmation: String? = nil
}

@MainActor
final class OverlayState: ObservableObject {
    @Published var model: OverlayModel?
    @Published var hovering = false
    /// Which hint is under the pointer. Kept here rather than in @State: the Command Line Tools
    /// SDK lacks the SwiftUI macro plugin that @State needs on macOS 27.
    @Published var hoveredHint: String?
    var onOpen: () -> Void = {}
    var onDismiss: () -> Void = {}
    var onLessLikeThis: () -> Void = {}
    var onMuteProject: () -> Void = {}
    var onUndo: () -> Void = {}
}

/// Hairline edge only in dark mode, where the shadow disappears against dark windows.
private struct CardEdge: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.overlay {
            if scheme == .dark {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.Color.border, lineWidth: 0.5)
            }
        }
    }
}

struct OverlayView: View {
    @ObservedObject var state: OverlayState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let model = state.model {
                if let confirmation = model.confirmation {
                    ConfirmationRow(text: confirmation, onUndo: state.onUndo)
                } else {
                    AlertCard(model: model, state: state)
                }
            }
        }
        .frame(width: Theme.cardWidth, alignment: .trailing)
        .padding(Theme.Space.m)  // room for the shadow inside the panel
        .animation(reduceMotion ? nil : Theme.Motion.enter, value: state.model)
    }
}

private struct AlertCard: View {
    let model: OverlayModel
    @ObservedObject var state: OverlayState

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Button(action: state.onOpen) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.utterance.title)
                            .font(Theme.Font.title)
                            .foregroundStyle(Theme.Color.foreground)
                            .lineLimit(2)
                        if let detail = model.utterance.detail, !detail.isEmpty {
                            Text(detail)
                                .font(model.detailIsCode ? Theme.Font.detail : Theme.Font.body)
                                .foregroundStyle(Theme.Color.textSecondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(model.utterance.title). \(model.utterance.detail ?? ""). Open")

            HStack(spacing: Theme.Space.m) {
                HintButton(keys: "↩", label: "Open", state: state, action: state.onOpen)
                HintButton(keys: "esc", label: "Dismiss", state: state, action: state.onDismiss)
                HintButton(keys: "L", label: "Less like this", state: state, action: state.onLessLikeThis)
                HintButton(keys: "M", label: "Mute project", short: "Mute", state: state, action: state.onMuteProject)
            }
            .padding(.leading, 7 + Theme.Space.s)  // align with the title, past the dot
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.m - 2)
        .frame(width: Theme.cardWidth, alignment: .leading)
        .background(Theme.Color.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .modifier(CardEdge())
        .shadow(color: Theme.Color.shadow, radius: 10, y: 3)
        .onHover { state.hovering = $0 }
    }

    private var dotColor: Color {
        switch model.urgency {
        case .blocking: Theme.Color.warning
        case .error: Theme.Color.danger
        case .info: Theme.Color.neutral
        }
    }
}

/// Keyboard hint that is also clickable. All hotkeys share the ⌃⌥ prefix, shown once on hover
/// as a tooltip rather than repeated four times.
private struct HintButton: View {
    let keys: String
    let label: String
    var short: String? = nil
    @ObservedObject var state: OverlayState
    let action: () -> Void
    private var hover: Bool { state.hoveredHint == label }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(keys).foregroundStyle(Theme.Color.textTertiary)
                Text(short ?? label).foregroundStyle(hover ? Theme.Color.foreground : Theme.Color.textSecondary)
            }
            .lineLimit(1)
            .fixedSize()
            .font(Theme.Font.hint)
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(hover ? Theme.Color.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { state.hoveredHint = label } else if state.hoveredHint == label { state.hoveredHint = nil }
        }
        .help("\(label) (⌃⌥\(keys == "↩" ? "Return" : keys == "esc" ? "Esc" : keys))")
        .accessibilityLabel(label)
    }
}

private struct ConfirmationRow: View {
    let text: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Text(text)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            Button("Undo", action: onUndo)
                .buttonStyle(.plain)
                .font(Theme.Font.body.weight(.medium))
                .foregroundStyle(Theme.Color.foreground)
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s + 2)
        .frame(width: Theme.cardWidth, alignment: .leading)
        .background(Theme.Color.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .modifier(CardEdge())
        .shadow(color: Theme.Color.shadow, radius: 10, y: 3)
        .frame(width: Theme.cardWidth)
    }
}
