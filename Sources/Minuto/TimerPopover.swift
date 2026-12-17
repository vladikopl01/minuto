import AppKit
import SwiftUI

private let timerDigits = Font.system(size: 52, weight: .semibold, design: .rounded).monospacedDigit()
private let readoutHeight: CGFloat = 88
private let sectionSpacing: CGFloat = 10
private let quickAdjustments = [-30, -10, -5, 5, 10, 30]
private let extensionMinutes = quickAdjustments.filter { $0 > 0 }

struct TimerPopover: View {
    @Environment(\.openWindow) private var openWindow
    @Bindable var timer: TimerModel
    let updates: AppUpdates
    @FocusState private var editingDuration: Bool
    @State private var clickMonitor: Any?
    @State private var isVisible = false

    var body: some View {
        VStack(spacing: 16) {
            timerSection

            VStack(spacing: 8) {
                SessionStats(
                    records: timer.records, kind: timer.run?.kind ?? timer.selectedKind, goal: timer.sessions.dailyGoal)

                if let error = timer.historyError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let version = updates.availableVersion, timer.run == nil {
                Button("Minuto \(version) available…") { updates.updater?.checkForUpdates() }
                    .buttonStyle(.borderless)
            }

            footer
        }
        .padding(18)
        .frame(width: 312)
        // MenuBarExtra keeps the popover and its timeline alive after dismissal.
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }

    private var timerSection: some View {
        VStack(spacing: sectionSpacing) {
            sessionHeader

            if let run = timer.run {
                VStack(spacing: 8) {
                    CountdownReadout(run: run, isVisible: isVisible)

                    ControlGroup {
                        ForEach(extensionMinutes, id: \.self) { minutes in
                            Button("+\(minutes)m") { timer.extend(by: minutes) }
                                .disabled(!timer.canExtend(by: minutes))
                                .accessibilityLabel("Add \(minutes) minutes to this timer")
                                .help("Add \(minutes) minutes to this timer")
                        }
                    }
                    .controlSize(.small)
                    .frame(height: 28)
                }
            } else {
                durationEditor
            }

            timerControls
        }
    }

    @ViewBuilder
    private var sessionHeader: some View {
        if let run = timer.run {
            Label {
                Text(run.deadline == nil ? "\(run.kind.title) paused" : run.kind.title)
            } icon: {
                Image(systemName: run.deadline == nil ? "pause.fill" : run.kind.systemImage)
                    .foregroundStyle(run.kind.isBreak ? run.kind.symbolTint : .secondary)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(height: SessionControls.height)
        } else {
            SessionControls(timer: timer)
        }
    }

    private var durationEditor: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                stepButton(by: -1)
                durationField
                stepButton(by: 1)
            }

            ControlGroup {
                ForEach(quickAdjustments, id: \.self) { change in
                    quickAdjustment(by: change)
                }
            }
            .controlSize(.small)
            .frame(height: 28)

            if !timer.durationInput.isEmpty && timer.inputMinutes == nil {
                Text("Enter a positive duration in whole minutes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func quickAdjustment(by change: Int) -> some View {
        let sign = change < 0 ? "-" : "+"
        let minutes = abs(change)

        return Button("\(sign)\(minutes)m") {
            timer.adjustDuration(by: change)
        }
        .accessibilityLabel(change < 0 ? "Subtract \(minutes) minutes" : "Add \(minutes) minutes")
        .disabled(change < 0 && timer.inputMinutes == 1)
    }

    private var durationField: some View {
        let shape = RoundedRectangle(cornerRadius: 14)

        return VStack(spacing: 0) {
            TextField("Minutes", text: $timer.durationInput, prompt: Text("–"))
                .font(timerDigits)
                .tint(timer.selectedKind.controlTint)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .focused($editingDuration)
                .accessibilityLabel("Duration in minutes")
                .onSubmit(start)

            Text("minutes")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 8)
        .frame(width: 148, height: readoutHeight)
        .background(.fill.quaternary, in: shape)
        .overlay {
            shape.strokeBorder(editingDuration ? timer.selectedKind.controlTint : Color.primary.opacity(0.10))
                .allowsHitTesting(false)
        }
        .onChange(of: editingDuration) { _, editing in
            if editing {
                // Observe clicks only while editing and let controls handle the same click.
                clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                    if let editor = event.window?.firstResponder as? NSTextView, editor.isFieldEditor,
                        !editor.bounds.contains(editor.convert(event.locationInWindow, from: nil))
                    {
                        editingDuration = false
                    }
                    return event
                }
            } else {
                removeClickMonitor()
            }
        }
        .onDisappear {
            editingDuration = false
            removeClickMonitor()
        }
    }

    private func removeClickMonitor() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    private func stepButton(by change: Int) -> some View {
        let label = change < 0 ? "Subtract one minute" : "Add one minute"

        return Button {
            timer.adjustDuration(by: change)
        } label: {
            Image(systemName: change < 0 ? "minus" : "plus")
                .frame(width: 22, height: 24)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .buttonRepeatBehavior(.enabled)
        .disabled(change < 0 && timer.inputMinutes == 1)
        .accessibilityLabel(label)
        .help(label)
    }

    private var timerControls: some View {
        HStack(spacing: 8) {
            if let run = timer.run {
                let paused = run.deadline == nil
                primaryButton(
                    paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill",
                    kind: run.kind, action: timer.toggleTimer
                )

                Button {
                    timer.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .frame(minWidth: 56, minHeight: 24)
                }
                .buttonStyle(.bordered)
            } else {
                primaryButton(
                    "Start \(timer.selectedKind.title)", systemImage: "play.fill", kind: timer.selectedKind,
                    action: start
                )
                .disabled(timer.inputMinutes == nil)
                .keyboardShortcut(.defaultAction)

                if let previous = timer.repeatableSession {
                    Button {
                        editingDuration = false
                        timer.repeatLastSession()
                    } label: {
                        Label("Repeat", systemImage: "arrow.clockwise")
                            .frame(minHeight: 24)
                    }
                    .buttonStyle(.bordered)
                    .help("Repeat \(previous.kind.title) for \(TimerText.compact(previous.scheduledSeconds))")
                    .accessibilityValue("\(previous.kind.title), \(TimerText.compact(previous.scheduledSeconds))")
                }
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 10))
    }

    @ViewBuilder
    private func primaryButton(
        _ title: LocalizedStringKey, systemImage: String, kind: SessionKind, action: @escaping () -> Void
    ) -> some View {
        let button = Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, minHeight: 24)
        }
        if kind.isBreak {
            button.buttonStyle(BreakActionStyle())
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                showWindow(HistoryView.windowID)
            } label: {
                Label("History", systemImage: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 18)
            }
            .keyboardShortcut("y")

            Button {
                showWindow(SettingsView.windowID)
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 18)
            }
            .keyboardShortcut(",")

            Button(action: timer.quit) {
                Label("Quit", systemImage: "power")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 18)
            }
            .keyboardShortcut("q")
            .accessibilityLabel("Quit Minuto")
        }
        .controlSize(.small)
        .font(.callout)
        .imageScale(.small)
        .labelStyle(.titleAndIcon)
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 7))
    }

    private func showWindow(_ id: String) {
        openWindow(id: id)
        // Opening a window from the menu bar doesn’t activate the app.
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func start() {
        guard timer.inputMinutes != nil else { return }
        editingDuration = false
        timer.start()
    }
}

// In the menu bar panel, a prominent button's orange tint can render as bright yellow.
struct BreakActionStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill = Color.breakActionFill(for: scheme, contrast: contrast)
        let pressed = fill.mix(with: .black, by: 0.12)
        return configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(.white)
            .frame(minHeight: 36)
            .background(configuration.isPressed ? pressed : fill, in: .rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

private struct CountdownReadout: View {
    let run: TimerRun
    let isVisible: Bool

    var body: some View {
        if isVisible && run.deadline != nil {
            TimelineView(.periodic(from: .now, by: 1)) { _ in readout }
        } else {
            readout
        }
    }

    private var readout: some View {
        let now = ClockReading()
        let date = Date.now
        let remaining = TimerText.clock(TimerText.roundedUpSeconds(run.remaining(at: now)))
        let elapsed = TimerText.clock(run.elapsed(at: now).components.seconds)

        return VStack(spacing: 0) {
            Text(remaining)
                .font(timerDigits)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("Time remaining")
                .accessibilityValue(remaining)

            HStack(spacing: 5) {
                Text("\(elapsed) elapsed")
                if let end = run.estimatedEnd(at: now, date: date) {
                    Text("·").accessibilityHidden(true)
                    if Calendar.current.isDate(end, inSameDayAs: date) {
                        Text("Ends at \(end, format: .dateTime.hour().minute())")
                    } else {
                        Text("Ends \(end, format: .dateTime.month().day().hour().minute())")
                    }
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: readoutHeight)
    }
}

struct SessionStats: View {
    let records: [SessionRecord]
    var kind: SessionKind = .focus
    var goal: Int64?
    @State private var today = Date.now

    var body: some View {
        let totals = SessionTotals(records: records, kind: kind, now: today)
        let focusGoal = kind.isBreak ? nil : goal

        HStack(spacing: 8) {
            stat("Previous", value: totals.previous.map(TimerText.clock) ?? "—")
            stat(
                focusGoal.map { "Today · \(TimerText.goalProgress(focused: totals.today, goal: $0))" } ?? "Today",
                value: TimerText.compact(totals.today)
            )
            .help(
                focusGoal.map { "Daily focus goal: \(TimerText.compact($0))" }
                    ?? (kind.isBreak ? "Time on breaks today" : "Time focused today"))
            stat("All time", value: TimerText.compact(totals.allTime))
        }
        .onAppear { today = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = .now }
    }

    private func stat(_ label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                // MenuBarExtra requests the minimum height. Only shrink values to fit their column width.
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
