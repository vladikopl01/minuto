import AppKit
import Carbon.HIToolbox

struct KeyCombination: Codable, Equatable {
    let keyCode: UInt16
    let key: String
    private let flags: UInt

    private static let modifierKeys: [(flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        self.flags = modifiers.intersection([.command, .option, .control, .shift]).rawValue
        self.key = key
    }

    init(event: NSEvent) {
        let label: String
        switch Int(event.keyCode) {
        case kVK_Space: label = "Space"
        case kVK_Return, kVK_ANSI_KeypadEnter: label = "↩"
        case kVK_LeftArrow: label = "←"
        case kVK_RightArrow: label = "→"
        case kVK_UpArrow: label = "↑"
        case kVK_DownArrow: label = "↓"
        default:
            if let special = event.specialKey,
                (NSEvent.SpecialKey.f1.rawValue...NSEvent.SpecialKey.f35.rawValue).contains(special.rawValue)
            {
                label = "F\(special.rawValue - NSEvent.SpecialKey.f1.rawValue + 1)"
            } else {
                let text = event.characters(byApplyingModifiers: []) ?? ""
                let printable = text.unicodeScalars.allSatisfy {
                    !$0.properties.isWhitespace && $0.properties.generalCategory != .privateUse
                        && $0.properties.generalCategory != .control
                }
                label = printable ? text.uppercased() : ""
            }
        }
        self.init(keyCode: event.keyCode, modifiers: event.modifierFlags, key: label)
    }

    private var modifiers: NSEvent.ModifierFlags { .init(rawValue: flags) }

    var isValid: Bool {
        // Avoid taking over single-modifier commands like Copy and Quit in other apps.
        !modifiers.intersection([.command, .control]).isEmpty && carbonModifiers.nonzeroBitCount >= 2 && !key.isEmpty
    }

    var label: String {
        Self.modifierKeys.filter { modifiers.contains($0.flag) }.map(\.symbol).joined() + key
    }

    var carbonModifiers: UInt32 {
        Self.modifierKeys.reduce(0) { result, item in
            modifiers.contains(item.flag) ? result | UInt32(item.carbon) : result
        }
    }
}

@MainActor
protocol HotKeyRegistration {
    func register(_ keys: KeyCombination) -> Bool
    func unregister()
}

/// Register just the selected combination with macOS.
@MainActor
final class GlobalHotKey: HotKeyRegistration {
    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var isPressed = false
    private static let signature: OSType = 0x4D6E7574  // Mnut

    init(action: @escaping () -> Void) {
        self.action = action
    }

    isolated deinit { unregister() }

    func register(_ keys: KeyCombination) -> Bool {
        guard keys.isValid, hotKey == nil else { return false }
        let target = GetApplicationEventTarget()
        var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(
            target,
            { _, event, context in
                var id = EventHotKeyID()
                guard let context,
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                    id.signature == GlobalHotKey.signature
                else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
                let pressed = GetEventKind(event) == kEventHotKeyPressed
                MainActor.assumeIsolated { owner.keyChanged(pressed: pressed) }
                return noErr
            },
            events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return false }

        let id = EventHotKeyID(signature: Self.signature, id: 1)
        guard
            RegisterEventHotKey(
                UInt32(keys.keyCode), keys.carbonModifiers, id, target, OptionBits(kEventHotKeyExclusive), &hotKey
            ) == noErr
        else {
            unregister()
            return false
        }
        return true
    }

    func keyChanged(pressed: Bool) {
        // Ignore repeats and the key release that can follow recording a new shortcut.
        guard pressed != isPressed else { return }
        isPressed = pressed
        if pressed { action() }
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        isPressed = false
    }
}
