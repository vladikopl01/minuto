import AppKit
import SwiftUI

private let timerDigits = Font.system(size: 52, weight: .semibold, design: .rounded).monospacedDigit()
private let readoutHeight: CGFloat = 88
private let sectionSpacing: CGFloat = 10
private let quickAdjustments = [-30, -10, -5, 5, 10, 30]
private let extensionMinutes = quickAdjustments.filter { $0 > 0 }

struct TimerPopover: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var timer: TimerModel
    let updates: AppUpdates
    @FocusState private var editingDuration: Bool
    @State private var clickMonitor: Any?
    @State private var today = Date.now
    private var isVisible: Bool { timer.isPopoverVisible }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: sectionSpacing) {
                sessionHeader

                if let run = timer.run {
                    CountdownReadout(timer: timer, run: run, end: run.estimatedEnd(at: ClockReading(), date: .now))
                } else {
                    durationEditor
                }

                timerControls
            }

            VStack(spacing: 8) {
                let kind = timer.run?.kind ?? timer.selectedKind
                LiveSessionStats(
                    timer: timer, saved: SessionTotals(records: timer.records, kind: kind, now: today), today: today
                )
                .accessibilityValue(timer.celebratingGoal ? "Daily focus goal reached" : "")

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
        .overlay(alignment: .bottom) {
            if isVisible && timer.celebratingGoal {
                GoalConfetti()
                    .frame(height: 200)
                    .padding(.bottom, 40)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(18)
        .frame(width: 312)
        // MenuBarExtra keeps its content alive after dismissal.
        .onAppear {
            today = .now
            timer.isPopoverVisible = true
        }
        .onDisappear { timer.isPopoverVisible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in today = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in today = .now }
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
            SessionControls(timer: timer, isVisible: isVisible)
        }
    }

    private var canStart: Bool { timer.focusUntil?.isValid ?? (timer.inputMinutes != nil) }

    private var durationEditor: some View {
        VStack(spacing: 8) {
            if let time = timer.focusUntil {
                HStack(spacing: 8) {
                    timeStepper("Hours", time: time, field: \.hours, step: 60)
                    Text(":").font(.system(size: 28, weight: .semibold, design: .rounded)).accessibilityHidden(true)
                    timeStepper("Minutes", time: time, field: \.minutes, step: 1)
                }
                .frame(height: readoutHeight)
            } else {
                HStack(spacing: 14) {
                    stepButton(by: -1)
                    durationField
                    stepButton(by: 1)
                }
            }

            ControlGroup {
                ForEach(quickAdjustments, id: \.self) { change in
                    quickAdjustment(by: change)
                }
            }
            .controlSize(.small)
            .frame(height: 28)

            finishPreview
        }
        .background {
            // Moving these shortcuts between two sets of buttons drops a binding when the editor changes.
            if isVisible {
                Group {
                    Button("Subtract one minute") { timer.adjustDuration(by: -1) }
                        .keyboardShortcut("-")
                        .disabled(atMinimum)
                    Button("Add one minute") { timer.adjustDuration(by: 1) }
                        .keyboardShortcut("+")
                }
                .hidden()
            }
        }
    }

    private var finishPreview: some View {
        HStack(spacing: 6) {
            if canStart && isVisible {
                TimelineView(.everyMinute) { context in
                    let now = context.date
                    if let end = timer.focusUntil?.next(after: now) {
                        let minutes = Int64(ceil(end.timeIntervalSince(now) / 60))
                        let day = Calendar.current.isDate(end, inSameDayAs: now) ? "Today" : "Tomorrow"
                        Text("\(day) · \(TimerText.compact(minutes * 60))")
                    } else if let minutes = timer.inputMinutes {
                        FinishTime(end: now.addingTimeInterval(TimeInterval(minutes * 60)))
                    }
                }
                if timer.selectedKind == .focus { Text("·").accessibilityHidden(true) }
            } else if !canStart, timer.focusUntil != nil {
                Text("Use 00–23 and 00–59.")
            } else if !canStart && !timer.durationInput.isEmpty {
                Text("Enter positive whole minutes.")
            }

            if timer.selectedKind == .focus {
                let label = timer.focusUntil == nil ? "Focus until…" : "Use duration"
                Button(label, action: toggleTimeEntry)
                    .buttonStyle(.link)
                    .foregroundStyle(Color.accentColor)
                    .popoverShortcut("u", when: isVisible, help: label)
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(height: 16)
    }

    private func toggleTimeEntry() {
        if timer.focusUntil == nil {
            editingDuration = false
            let minutes = timer.inputMinutes ?? timer.sessions.focusMinutes
            timer.focusUntil = FocusDeadline(Date.now.addingTimeInterval(TimeInterval(minutes * 60)))
        } else {
            timer.focusUntil = nil
            editingDuration = true
        }
    }

    private func timeStepper(
        _ label: String, time: FocusDeadline, field: WritableKeyPath<FocusDeadline, String>, step: Int
    ) -> some View {
        // SwiftUI can read the field once more while removing the editor.
        let value = Binding(
            get: { (timer.focusUntil ?? time)[keyPath: field] },
            set: { timer.focusUntil?[keyPath: field] = $0 }
        )
        return FocusTimeStepper(
            label: label, value: value, adjust: { timer.adjustDuration(by: step * $0) }, start: start)
    }

    private var atMinimum: Bool { timer.focusUntil == nil && timer.inputMinutes == 1 }

    private func quickAdjustment(by change: Int) -> some View {
        let sign = change < 0 ? "-" : "+"
        let minutes = abs(change)

        return Button("\(sign)\(minutes)m") {
            timer.adjustDuration(by: change)
        }
        .accessibilityLabel(change < 0 ? "Subtract \(minutes) minutes" : "Add \(minutes) minutes")
        .disabled(change < 0 && atMinimum)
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
        .disabled(change < 0 && atMinimum)
        .accessibilityLabel(label)
        .help("\(label) (⌘\(change < 0 ? "-" : "+"))")
    }

    private var timerControls: some View {
        let animate = isVisible && !reduceMotion
        return HStack(spacing: 8) {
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
                .disabled(!canStart)
                .keyboardShortcut(isVisible ? .defaultAction : nil)

                if let stop = timer.undoableStop {
                    UndoStopButton(kind: stop.kind, deadline: stop.deadline, isVisible: isVisible) {
                        timer.undoStop()
                    }
                    .transition(.opacity.animation(animate ? .easeOut(duration: 0.09) : nil))
                } else if let previous = timer.repeatableSession {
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
        // Clear the Undo label before the leading button expands into its space.
        .animation(animate ? .smooth(duration: 0.22).delay(0.07) : nil, value: timer.canUndoStop)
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
            .keyboardShortcut(isVisible ? KeyboardShortcut("y") : nil)

            Button {
                showWindow(SettingsView.windowID)
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 18)
            }
            .keyboardShortcut(isVisible ? KeyboardShortcut(",") : nil)

            Button(action: timer.quit) {
                Label("Quit", systemImage: "power")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 18)
            }
            .keyboardShortcut(isVisible ? KeyboardShortcut("q") : nil)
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
        guard canStart else { return }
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

private struct FinishTime: View {
    let end: Date

    var body: some View {
        let calendar = Calendar.current
        if calendar.isDateInToday(end) {
            Text("Ends at \(end, format: .dateTime.hour().minute())")
        } else if calendar.isDateInTomorrow(end) {
            Text("Ends tomorrow at \(end, format: .dateTime.hour().minute())")
        } else {
            Text("Ends \(end, format: .dateTime.month().day().hour().minute())")
        }
    }
}

private struct CountdownReadout: View {
    let timer: TimerModel
    let run: TimerRun
    let end: Date?

    var body: some View {
        let left = run.remaining(at: timer.popoverTime)
        let remaining = TimerText.clock(TimerText.roundedUpSeconds(left))
        let elapsed = TimerText.clock((run.duration - left).components.seconds)

        return VStack(spacing: 8) {
            Text(remaining)
                .font(timerDigits)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("Time remaining")
                .accessibilityValue(remaining)
                .frame(height: readoutHeight)

            TimerExtensions(timer: timer)

            HStack(spacing: 5) {
                Text("\(elapsed) elapsed")
                if let end {
                    Text("·").accessibilityHidden(true)
                    FinishTime(end: end)
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(height: 16)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TimerExtensions: View {
    let timer: TimerModel

    var body: some View {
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
}

private struct LiveSessionStats: View {
    let timer: TimerModel
    let saved: SessionTotals
    let today: Date

    var body: some View {
        let run = timer.run
        let totals = saved.including(run, at: timer.popoverTime, date: today)
        let goal = totals.kind.isBreak ? nil : timer.sessions.dailyGoal
        let reached = goal.map { saved.today < $0 && totals.today >= $0 } ?? false
        SessionStats(totals: totals, goal: goal, live: run != nil)
            .onChange(of: timer.isPopoverVisible && reached, initial: true) { _, crossed in
                if crossed { timer.celebrateGoalIfReached(from: saved.today, to: totals.today, date: today) }
            }
    }
}

struct SessionStats: View {
    let totals: SessionTotals
    var goal: Int64?
    var live = false

    var body: some View {
        HStack(spacing: 8) {
            Stat(label: "Previous", seconds: totals.previous, clock: true)
            Stat(
                label: goal.map { "Today · \(TimerText.goalProgress(focused: totals.today, goal: $0))" } ?? "Today",
                seconds: totals.today, clock: live
            )
            .help(
                goal.map { "Daily focus goal: \(TimerText.compact($0))" }
                    ?? (totals.kind.isBreak ? "Time on breaks today" : "Time focused today"))
            Stat(label: "All time", seconds: totals.allTime, clock: live)
        }
    }
}

private struct Stat: View {
    let label: String
    let seconds: Int64?
    let clock: Bool

    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(seconds.map(clock ? TimerText.clock : TimerText.compact) ?? "—")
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
