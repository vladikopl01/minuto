import AppKit
import SwiftUI

@main
struct MinutoApp: App {
    @State private var timer: TimerModel
    private let shortcut: TimerShortcut
    private let updates: AppUpdates

    init() {
        let timer = TimerModel()
        timer.notifications.install(for: timer)
        timer.observeSystemEvents()
        shortcut = TimerShortcut(hotKey: GlobalHotKey(action: timer.toggleTimer))
        updates = AppUpdates(timer: timer)
        _timer = State(initialValue: timer)
    }

    var body: some Scene {
        MenuBarExtra {
            TimerPopover(timer: timer, updates: updates)
        } label: {
            TimerMenuBarLabel(timer: timer)
        }
        .menuBarExtraStyle(.window)
        .onChange(of: timer.run == nil) { _, idle in
            if idle { updates.installIfIdle() }
        }
        // The menu bar panel can ignore a view's preferred color scheme.
        .onChange(of: timer.appearance, initial: true) { _, appearance in
            NSApplication.shared.appearance = appearance.nativeAppearance
        }

        Window("Session History", id: HistoryView.windowID) {
            HistoryView(timer: timer)
        }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .defaultSize(width: 560, height: 480)
        .windowResizability(.contentMinSize)

        Window("Minuto Settings", id: SettingsView.windowID) {
            SettingsView(timer: timer, shortcut: shortcut, updates: updates)
        }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .defaultSize(width: 640, height: 460)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit Minuto", action: timer.quit)
                    .keyboardShortcut("q")
            }
        }
    }
}

struct TimerMenuBarLabel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    let timer: TimerModel

    var body: some View {
        let countdown = timer.menuTime.flatMap { time in
            Self.countdownImage(icon: timer.menuIcon, time: time, scale: displayScale)
        }
        let image = countdown.map(Image.init(nsImage:)) ?? timer.menuIcon.image

        HStack(spacing: 4) {
            image
                .symbolEffect(.wiggle, options: .nonRepeating, value: reduceMotion ? 0 : timer.completionCount)

            if countdown == nil, let time = timer.menuTime {
                Text(verbatim: time).monospacedDigit()
            }
        }
        .accessibilityLabel(timer.menuAccessibilityLabel)
    }

    // MenuBarExtra strips digit styling from its native text title.
    static func countdownImage(icon: MenuBarIcon, time: String, scale: CGFloat) -> NSImage? {
        let label = HStack(spacing: 4) {
            icon.image.frame(width: MenuBarIcon.size.width)
            Text(verbatim: time).monospacedDigit()
        }
        // Render an opaque mask so the menu bar applies its tint only once.
        .foregroundStyle(.black)
        let renderer = ImageRenderer(content: label)
        renderer.scale = scale
        let image = renderer.nsImage
        image?.isTemplate = true
        return image
    }
}
