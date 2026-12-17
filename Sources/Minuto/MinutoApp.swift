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

    // MenuBarExtra strips digit styling from its title. Draw a template directly
    // so Clock mode doesn't need a SwiftUI layout and ImageRenderer every second.
    static func countdownImage(icon: MenuBarIcon, time: String, scale: CGFloat) -> NSImage? {
        guard let symbol = icon.mask else { return nil }
        let label = NSAttributedString(
            string: time,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
                .foregroundColor: NSColor.black,
            ])
        let textSize = label.size()
        let textX = MenuBarIcon.size.width + 4
        let size = CGSize(
            width: textX + ceil(textSize.width * scale) / scale, height: max(MenuBarIcon.size.height, textSize.height))
        let image = NSImage(size: size, flipped: false) { rect in
            let origin = CGPoint(
                x: (MenuBarIcon.size.width - symbol.size.width) / 2, y: rect.midY - symbol.size.height / 2)
            symbol.draw(in: CGRect(origin: origin, size: symbol.size))
            label.draw(at: CGPoint(x: textX, y: rect.midY - textSize.height / 2))
            return true
        }
        image.isTemplate = true
        return image
    }
}
