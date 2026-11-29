import Carbon.HIToolbox

/// Global hotkeys through the Carbon hotkey API: works without Accessibility or Input
/// Monitoring permission and never steals focus from the app you are typing in.
@MainActor
final class Hotkeys {
    enum Action: UInt32, CaseIterable {
        case open = 1, dismiss, lessLikeThis, muteProject

        /// ⌃⌥ + key. Rare enough not to clash with editors.
        var keyCode: UInt32 {
            switch self {
            case .open: UInt32(kVK_Return)
            case .dismiss: UInt32(kVK_Escape)
            case .lessLikeThis: UInt32(kVK_ANSI_L)
            case .muteProject: UInt32(kVK_ANSI_M)
            }
        }

        var symbol: String {
            switch self {
            case .open: "⌃⌥↩"
            case .dismiss: "⌃⌥⎋"
            case .lessLikeThis: "⌃⌥L"
            case .muteProject: "⌃⌥M"
            }
        }
    }

    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    nonisolated(unsafe) private static var callback: ((Action) -> Void)?

    func register(_ onPress: @escaping (Action) -> Void) {
        Self.callback = onPress
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let action = Action(rawValue: id.id) {
                DispatchQueue.main.async { Hotkeys.callback?(action) }
            }
            return noErr
        }, 1, &spec, nil, &handler)

        for action in Action.allCases {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4C4B4F54), id: action.rawValue)  // 'LKOT'
            RegisterEventHotKey(action.keyCode, UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
            if let ref { refs.append(ref) }
        }
    }
}
