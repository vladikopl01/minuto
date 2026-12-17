import Carbon.HIToolbox
import SwiftUI

@MainActor
@Observable
final class TimerShortcut {
    private static let preference = "timerShortcut"
    private let defaults: UserDefaults
    private let hotKey: any HotKeyRegistration
    private(set) var keys: KeyCombination?
    private(set) var isRecording = false
    private var error: String?

    init(hotKey: any HotKeyRegistration, defaults: UserDefaults = .standard) {
        self.hotKey = hotKey
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.preference),
            let saved = try? JSONDecoder().decode(KeyCombination.self, from: data), saved.isValid
        {
            keys = saved
            restoreShortcut()
        }
    }

    var hint: String {
        if let error { return error }
        if isRecording { return "Use ⌘ or ⌃ with another modifier and a key. Esc cancels." }
        return "Start, pause, or resume from any app."
    }

    func beginRecording() {
        hotKey.unregister()
        error = nil
        isRecording = true
    }

    func record(_ newKeys: KeyCombination) {
        guard isRecording else { return }
        guard newKeys.isValid else {
            error = "Try two modifiers and a key, like ⌃⌥M."
            return
        }
        guard hotKey.register(newKeys) else {
            error = "That shortcut is unavailable. Try another."
            return
        }
        keys = newKeys
        defaults.set(try? JSONEncoder().encode(newKeys), forKey: Self.preference)
        error = nil
        isRecording = false
    }

    func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        restoreShortcut()
    }

    private func restoreShortcut() {
        error = nil
        if let keys, !hotKey.register(keys) {
            error = "Shortcut unavailable. Record another combination."
        }
    }

    func clear() {
        hotKey.unregister()
        keys = nil
        defaults.removeObject(forKey: Self.preference)
        error = nil
        isRecording = false
    }
}

struct ShortcutSettings: View {
    let shortcut: TimerShortcut

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    ShortcutRecorder(shortcut: shortcut)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Global shortcut").fontWeight(.medium)
                        Text(shortcut.hint)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Section("Timer setup") {
                keys("Start timer", "Return")
                keys("Focus", "⌘ F")
                keys("Break", "⌘ B")
                keys("Toggle Focus until", "⌘ U")
                keys("Select saved timer", "⌘ 1", "⌘ 2", "⌘ 3")
                keys("Adjust by one minute", "⌘ −", "⌘ +")
            }
            Section("Popover") {
                keys("Open History", "⌘ Y")
                keys("Open Settings", "⌘ ,")
                keys("Quit Minuto", "⌘ Q")
            }
            Section("History") {
                keys("Undo last edit", "⌘ Z")
            }
        }
    }

    private func keys(_ title: LocalizedStringKey, _ labels: String...) -> some View {
        LabeledContent(title) {
            HStack(spacing: 5) {
                ForEach(labels, id: \.self) { label in
                    Text(verbatim: label)
                        .font(.callout.weight(.medium).monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.fill.quaternary, in: .rect(cornerRadius: 5))
                }
            }
            .fixedSize()
        }
    }
}

private struct ShortcutRecorder: View {
    let shortcut: TimerShortcut
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            if shortcut.isRecording {
                Button("Cancel", action: cancel)
            } else {
                Button(shortcut.keys?.label ?? "Record Shortcut", action: record)
                    .accessibilityLabel("Record global shortcut")
                    .accessibilityValue(shortcut.keys?.label ?? "Unassigned")
                if shortcut.keys != nil {
                    Button("Clear shortcut", systemImage: "xmark.circle.fill", action: shortcut.clear)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Clear shortcut")
                }
            }
        }
        .fixedSize()
        .onDisappear(perform: cancel)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            cancel()
        }
    }

    private func record() {
        shortcut.beginRecording()
        // Only capture keys delivered to Minuto while the user is recording.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.isARepeat { return nil }
            switch Int(event.keyCode) {
            case kVK_Escape:
                cancel()
            case kVK_Tab:
                cancel()
                return event
            default:
                shortcut.record(KeyCombination(event: event))
                if !shortcut.isRecording { removeMonitor() }
            }
            return nil
        }
    }

    private func cancel() {
        removeMonitor()
        shortcut.cancelRecording()
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
