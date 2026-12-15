import AppKit
import Carbon.HIToolbox
import Testing
@testable import Minuto

@MainActor
struct ShortcutTests {
    private final class TestHotKey: HotKeyRegistration {
        var unavailable: KeyCombination?
        var registered: KeyCombination?

        func register(_ keys: KeyCombination) -> Bool {
            guard keys != unavailable, registered == nil else { return false }
            registered = keys
            return true
        }

        func unregister() { registered = nil }
    }

    private let keys = KeyCombination(keyCode: UInt16(kVK_ANSI_M), modifiers: [.control, .option], key: "M")

    @Test func shortcutIsOptInAndCanBeSavedReplacedAndCleared() throws {
        try withPreferences { defaults in
            let first = TestHotKey()
            let shortcut = TimerShortcut(hotKey: first, defaults: defaults)
            #expect(first.registered == nil)
            shortcut.beginRecording()
            shortcut.record(keys)
            #expect(first.registered == keys)
            #expect(!shortcut.isRecording)
            #expect(shortcut.keys?.label == "⌃⌥M")
            #expect(first.registered?.carbonModifiers == UInt32(controlKey | optionKey))

            let next = TestHotKey()
            let reopened = TimerShortcut(hotKey: next, defaults: defaults)
            #expect(next.registered == keys)
            reopened.beginRecording()
            #expect(next.registered == nil)
            let replacement = KeyCombination(keyCode: UInt16(kVK_Space), modifiers: [.shift, .command], key: "Space")
            reopened.record(replacement)
            #expect(next.registered == replacement)
            reopened.clear()
            #expect(next.registered == nil)
            #expect(TimerShortcut(hotKey: TestHotKey(), defaults: defaults).keys == nil)
        }
    }

    @Test func cancelledRecordingRestoresThePreviousShortcutAfterAConflict() throws {
        try withPreferences { defaults in
            let hotKey = TestHotKey()
            let shortcut = TimerShortcut(hotKey: hotKey, defaults: defaults)
            shortcut.beginRecording()
            shortcut.record(keys)
            shortcut.beginRecording()
            let unavailable = KeyCombination(keyCode: UInt16(kVK_ANSI_T), modifiers: [.option, .command], key: "T")
            hotKey.unavailable = unavailable
            shortcut.record(unavailable)
            #expect(shortcut.isRecording)
            #expect(hotKey.registered == nil)
            shortcut.cancelRecording()
            #expect(hotKey.registered == keys)
            #expect(TimerShortcut(hotKey: TestHotKey(), defaults: defaults).keys == keys)
        }
    }

    @Test func typingAndCommonCommandsCannotBecomeGlobalShortcuts() {
        let modifiers: [NSEvent.ModifierFlags] = [[], .shift, .command, [.command, .capsLock], [.option, .shift]]
        for flags in modifiers {
            #expect(!KeyCombination(keyCode: UInt16(kVK_ANSI_C), modifiers: flags, key: "C").isValid)
        }
    }

    private func withPreferences(_ test: (UserDefaults) -> Void) throws {
        let suite = "MinutoTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        test(defaults)
    }
}
