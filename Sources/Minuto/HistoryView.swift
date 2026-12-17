import SwiftUI

struct HistoryView: View {
    static let windowID = "history"

    let timer: TimerModel
    @Environment(\.calendar) private var calendar
    @State private var today = Date.now
    @State private var weekDate: Date?

    var body: some View {
        VStack(spacing: 16) {
            if let error = timer.historyError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }

            if timer.records.isEmpty && timer.historyError == nil {
                ContentUnavailableView(
                    "No sessions yet", systemImage: "clock.arrow.circlepath",
                    description: Text("Sessions appear here when you finish or stop a timer.")
                )
            } else if !timer.records.isEmpty,
                let week = SessionWeek(
                    containing: weekDate ?? today, records: timer.records, now: today, calendar: calendar
                ), let first = week.days.first, let last = week.days.last
            {
                HStack {
                    Text((first.date..<last.date).formatted(.interval.month(.abbreviated).day().year()))
                        .font(.headline)
                    Spacer()
                    navigation(for: week)
                }

                if week.sessionCount == 0 {
                    ContentUnavailableView("No sessions this week", systemImage: "calendar")
                } else {
                    WeekDetails(week: week, goal: timer.sessions.dailyGoal, edit: timer.editSession)
                        .id(first.date)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 480, minHeight: 400, alignment: .top)
        .toolbar {
            if timer.canUndoHistoryEdit {
                Button("Undo", systemImage: "arrow.uturn.backward", action: timer.undoHistoryEdit)
                    .keyboardShortcut("z")
                    .help("Undo last history change")
            }
        }
        .onAppear { today = .now }
        .onDisappear { timer.clearHistoryUndo() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = .now }
    }

    @ViewBuilder
    private func navigation(for week: SessionWeek) -> some View {
        Button("This Week") { weekDate = nil }
            .disabled(week.next == nil)
        ControlGroup {
            Button("Previous week", systemImage: "chevron.left") { weekDate = week.previous }
                .disabled(week.previous == nil)
                .help("Previous week")
            Button("Next week", systemImage: "chevron.right") {
                guard let next = week.next else { return }
                weekDate = calendar.isDate(next, equalTo: today, toGranularity: .weekOfYear) ? nil : next
            }
            .disabled(week.next == nil)
            .help("Next week")
        }
        .labelStyle(.iconOnly)
    }
}

private struct WeekDetails: View {
    let week: SessionWeek
    let goal: Int64?
    let edit: (SessionWeek.Entry, TimerModel.HistoryAction) -> Void
    @State private var selection: Date?

    var body: some View {
        let selected =
            week.days.first { $0.date == selection && !$0.sessions.isEmpty }
            ?? week.days.last { !$0.sessions.isEmpty }
        let peak = week.days.map(\.seconds).max() ?? 0

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(TimerText.compact(week.seconds))
                .font(.system(.largeTitle, design: .rounded, weight: .semibold).monospacedDigit())
            Text("^[\(week.sessionCount) session](inflect: true)")
                .foregroundStyle(.secondary)
            Spacer()
            if week.breakSeconds > 0 {
                Label {
                    Text("\(TimerText.compact(week.breakSeconds)) on breaks")
                } icon: {
                    SessionKind.rest.historyIcon
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Breaks: \(duration(week.breakSeconds))")
            }
        }

        HStack(spacing: 4) {
            ForEach(week.days, id: \.date) { day in
                dayButton(day, peak: peak, selected: day.date == selected?.date)
            }
        }

        if let selected {
            dayHeader(selected)
                .padding(.top, 4)

            SessionList(sessions: selected.sessions, edit: edit)
                .id(selected.date)
        }
    }

    private func dayHeader(_ day: SessionWeek.Day) -> some View {
        let date = Text(day.date, format: .dateTime.weekday(.wide).month(.wide).day())
            .font(.headline)
        let totals = HStack(spacing: 10) {
            if let goal {
                let progress = TimerText.goalProgress(focused: day.seconds, goal: goal)
                Text(progress)
                    .accessibilityLabel("\(progress) of daily focus goal of \(duration(goal))")
                    .help("Daily focus goal: \(TimerText.compact(goal))")
                Divider().frame(height: 12)
            }
            sessionTotal(.focus, seconds: day.seconds)
            Divider().frame(height: 12)
            sessionTotal(.rest, seconds: day.breakSeconds)
        }
        .monospacedDigit()

        return ViewThatFits(in: .horizontal) {
            HStack {
                date
                Spacer()
                totals
            }
            VStack(alignment: .leading, spacing: 8) {
                date
                totals
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sessionTotal(_ kind: SessionKind, seconds: Int64) -> some View {
        Label {
            Text(duration(seconds))
        } icon: {
            kind.historyIcon
        }
        .accessibilityLabel("\(kind.title): \(duration(seconds))")
        .help(kind.title)
    }

    private func dayButton(_ day: SessionWeek.Day, peak: Int64, selected: Bool) -> some View {
        let fraction = CGFloat(day.seconds) / CGFloat(max(1, peak))
        let tile = RoundedRectangle(cornerRadius: 10)
        let date = Text(day.date, format: .dateTime.weekday(.wide).month().day())
        return Button {
            selection = day.date
        } label: {
            VStack(spacing: 6) {
                Text(day.sessions.isEmpty ? "—" : TimerText.compact(day.seconds))
                    .font(.caption.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                RoundedRectangle(cornerRadius: 4)
                    .fill(SessionKind.focus.tint.opacity(selected ? 1 : 0.5))
                    .frame(width: 24, height: day.seconds > 0 ? max(2, 64 * fraction) : 0)
                    .frame(height: 64, alignment: .bottom)
                Text(day.date, format: .dateTime.weekday(.abbreviated))
                    .font(.subheadline.weight(selected ? .semibold : .regular))
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(SessionKind.focus.tint.opacity(selected ? 0.12 : 0), in: tile)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(day.sessions.isEmpty)
        .overlay {
            if day.isToday {
                tile.strokeBorder(SessionKind.focus.tint, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(day.isToday ? Text("Today, \(date)") : date)
        .accessibilityValue(Duration.seconds(day.seconds).formatted(.units(width: .wide)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SessionList: View {
    let sessions: [SessionWeek.Entry]
    let edit: (SessionWeek.Entry, TimerModel.HistoryAction) -> Void
    @State private var overflow: Edge.Set = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let gutter = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)

    var body: some View {
        List {
            ForEach(sessions, id: \.index) { entry in
                HStack(spacing: 6) {
                    sessionRow(entry.record)
                    Menu {
                        sessionActions(entry)
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 22, height: 22)
                            .contentShape(.rect)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        "Actions for \(entry.record.kind.title) at \(entry.record.endedAt, style: .time)"
                    )
                    .help("Session actions")
                }
                .contentShape(.rect)
                .contextMenu { sessionActions(entry) }
                .padding(.trailing, gutter)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .onScrollGeometryChange(for: Edge.Set.self, of: Self.overflowingEdges) { _, edges in
            overflow = edges
        }
        .mask {
            VStack(spacing: 0) {
                fade(.top)
                Color.black
                fade(.bottom)
            }
            .overlay(alignment: .trailing) { Color.black.frame(width: gutter) }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: overflow)
        }
        // Move the native scroller into the window margin, keeping the durations aligned.
        .padding(.trailing, -gutter)
    }

    @ViewBuilder
    private func sessionActions(_ entry: SessionWeek.Entry) -> some View {
        let other = entry.record.kind.nextSession
        Button("Change to \(other.title)", systemImage: other.systemImage) {
            edit(entry, .changeType)
        }
        Divider()
        Button("Delete Session", systemImage: "trash", role: .destructive) {
            edit(entry, .delete)
        }
    }

    nonisolated static func overflowingEdges(_ geometry: ScrollGeometry) -> Edge.Set {
        let height = geometry.contentSize.height
        guard geometry.containerSize.height > 0, height > geometry.containerSize.height else { return [] }
        var edges: Edge.Set = []
        if geometry.visibleRect.minY > 0 { edges.insert(.top) }
        if geometry.visibleRect.maxY < height { edges.insert(.bottom) }
        return edges
    }

    private func fade(_ edge: Edge.Set) -> some View {
        let visible = overflow.contains(edge) && !reduceTransparency
        return LinearGradient(
            colors: [visible ? .clear : .black, .black],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: 14)
    }

    private func sessionRow(_ session: SessionRecord) -> some View {
        let completed = session.completed
        return HStack(spacing: 10) {
            Text(session.endedAt, style: .time)
                .foregroundStyle(.secondary)
                .frame(minWidth: 42, alignment: .trailing)
                .accessibilityLabel("Ended at \(session.endedAt, style: .time)")
            Label {
                Text(session.kind.title)
                    .fontWeight(.medium)
            } icon: {
                session.kind.historyIcon
            }
            .frame(minWidth: 80, alignment: .leading)
            Label {
                Text(completed ? "Completed" : "Stopped early")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: completed ? "checkmark.circle.fill" : "stop.fill")
                    .foregroundStyle(completed ? .green : .red)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Text(duration(session.elapsedSeconds))
                    .fontWeight(.medium)
                if !completed {
                    Text("of \(duration(session.scheduledSeconds))")
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize()
        }
        .monospacedDigit()
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

private extension SessionKind {
    var historyIcon: some View {
        Image(systemName: systemImage)
            .foregroundStyle(controlTint)
    }
}

private func duration(_ seconds: Int64) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
}
