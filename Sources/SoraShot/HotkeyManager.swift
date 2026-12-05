import AppKit
import Carbon

enum HotkeyAction: UInt32, CaseIterable {
    case captureArea = 1
    case captureAreaF1 = 2
    case ocrArea = 3
    case longScreenshot = 4
    case pinClipboard = 5
    case quickCapture = 6
    case togglePins = 7

    var userDefaultsKey: String {
        switch self {
        case .captureArea: return "SoraShotShortcut_captureArea"
        case .captureAreaF1: return "SoraShotShortcut_captureAreaF1"
        case .ocrArea: return "SoraShotShortcut_ocrArea"
        case .longScreenshot: return "SoraShotShortcut_longScreenshot"
        case .pinClipboard: return "SoraShotShortcut_pinClipboard"
        case .quickCapture: return "SoraShotShortcut_quickCapture"
        case .togglePins: return "SoraShotShortcut_togglePins"
        }
    }

    var defaultBinding: ShortcutBinding {
        switch self {
        case .captureArea:
            return ShortcutBinding(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(controlKey | shiftKey))
        case .captureAreaF1:
            return ShortcutBinding(keyCode: UInt32(kVK_F1), carbonModifiers: 0)
        case .ocrArea:
            return ShortcutBinding(keyCode: UInt32(kVK_ANSI_O), carbonModifiers: UInt32(controlKey | shiftKey))
        case .longScreenshot:
            return ShortcutBinding(keyCode: UInt32(kVK_ANSI_L), carbonModifiers: UInt32(controlKey | shiftKey))
        case .pinClipboard:
            return ShortcutBinding(keyCode: UInt32(kVK_ANSI_P), carbonModifiers: UInt32(controlKey | shiftKey))
        case .quickCapture:
            return ShortcutBinding(keyCode: UInt32(kVK_F1), carbonModifiers: UInt32(shiftKey))
        case .togglePins:
            return ShortcutBinding(keyCode: UInt32(kVK_F3), carbonModifiers: UInt32(shiftKey))
        }
    }
}

struct ShortcutBinding: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    var displayString: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        s += Self.keyName(for: keyCode)
        return s
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        return mods
    }

    static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_F13: return "F13"
        case kVK_F14: return "F14"
        case kVK_F15: return "F15"
        case kVK_F16: return "F16"
        case kVK_F17: return "F17"
        case kVK_F18: return "F18"
        case kVK_F19: return "F19"
        case kVK_F20: return "F20"
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Grave: return "`"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        default: return "Key(\(keyCode))"
        }
    }

    static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        switch Int(keyCode) {
        case kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
             kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
             kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18,
             kVK_F19, kVK_F20:
            return true
        default:
            return false
        }
    }
}

@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()

    var onAction: ((HotkeyAction) -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private(set) var failedActions: Set<HotkeyAction> = []

    var useF1Shortcut: Bool {
        get {
            if UserDefaults.standard.object(forKey: "SoraShotUseF1") == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: "SoraShotUseF1")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "SoraShotUseF1")
            reregisterAll()
        }
    }

    private init() {
        installEventHandler()
    }

    func binding(for action: HotkeyAction) -> ShortcutBinding {
        if let data = UserDefaults.standard.data(forKey: action.userDefaultsKey),
           let decoded = try? JSONDecoder().decode(ShortcutBinding.self, from: data) {
            return decoded
        }
        return action.defaultBinding
    }

    func setBinding(_ binding: ShortcutBinding, for action: HotkeyAction) {
        if let data = try? JSONEncoder().encode(binding) {
            UserDefaults.standard.set(data, forKey: action.userDefaultsKey)
        }
        reregisterAll()
    }

    func resetDefaults() {
        for action in HotkeyAction.allCases {
            UserDefaults.standard.removeObject(forKey: action.userDefaultsKey)
        }
        UserDefaults.standard.set(true, forKey: "SoraShotUseF1")
        reregisterAll()
    }

    func isRegistrationFailed(for action: HotkeyAction) -> Bool {
        failedActions.contains(action)
    }

    func conflictingAction(for newBinding: ShortcutBinding, excluding action: HotkeyAction) -> HotkeyAction? {
        for other in HotkeyAction.allCases where other != action {
            if other == .captureAreaF1 && !useF1Shortcut { continue }
            if binding(for: other) == newBinding {
                return other
            }
        }
        return nil
    }

    func reregisterAll() {
        unregisterAll()
        for action in HotkeyAction.allCases {
            if action == .captureAreaF1 && !useF1Shortcut { continue }
            let b = binding(for: action)
            register(action: action, keyCode: b.keyCode, modifiers: b.carbonModifiers)
        }
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        failedActions.removeAll()
    }

    private func register(action: HotkeyAction, keyCode: UInt32, modifiers: UInt32) {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x534E4950), id: action.rawValue) // 'SNIP'
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status == noErr, let ref = hotKeyRef {
            hotKeyRefs[action.rawValue] = ref
        } else {
            failedActions.insert(action)
        }
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event = event, let userData = userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, let action = HotkeyAction(rawValue: hotKeyID.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    manager.onAction?(action)
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
        if status != noErr {
            eventHandlerRef = nil
        }
    }
}
