import SwiftUI

struct HistoryMonth {
    let start: Date
    let dates: [Date]
    let weekdays: [String]
    let sessionDays: Set<Date>

    init?(containing date: Date, records: [SessionRecord], calendar: Calendar) {
        guard let month = calendar.dateInterval(of: .month, for: date),
            let firstWeek = calendar.dateInterval(of: .weekOfYear, for: month.start)
        else { return nil }
        start = month.start
        let symbols = calendar.shortStandaloneWeekdaySymbols
        weekdays = (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
        // Keep six weeks visible so month navigation never moves the popover.
        dates = (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: firstWeek.start) }
        sessionDays = Set(
            records.lazy.map(\.endedAt).filter { $0 >= month.start && $0 < month.end }.map(calendar.startOfDay(for:)))
    }
}

struct HistoryCalendar: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.layoutDirection) private var direction
    @FocusState private var focusedDay: Date?
    @State private var displayedDate: Date
    let selection: Date
    let today: Date
    let records: [SessionRecord]
    let select: (Date) -> Void

    init(selection: Date, today: Date, records: [SessionRecord], select: @escaping (Date) -> Void) {
        self.selection = selection
        self.today = today
        self.records = records
        self.select = select
        _displayedDate = State(initialValue: selection)
    }

    var body: some View {
        if let month = HistoryMonth(containing: displayedDate, records: records, calendar: calendar) {
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text(month.start, format: .dateTime.month(.wide).year()).font(.headline)
                    Spacer()
                    Button("Today") { select(calendar.startOfDay(for: today)) }
                    monthButton(-1, month: month)
                    monthButton(1, month: month)
                }
                .controlSize(.small)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                    ForEach(month.weekdays.indices, id: \.self) { index in
                        Text(month.weekdays[index])
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(height: 20)
                            .accessibilityHidden(true)
                    }
                    ForEach(month.dates, id: \.self) { day in
                        if calendar.isDate(day, equalTo: month.start, toGranularity: .month) {
                            dayButton(day, hasSessions: month.sessionDays.contains(day))
                        } else {
                            Color.clear.frame(height: 33)
                        }
                    }
                }
                .onMoveCommand(perform: moveFocus)
            }
            .padding(14)
            .frame(width: 290)
            .onAppear { focusedDay = calendar.startOfDay(for: selection) }
        }
    }

    private func monthButton(_ change: Int, month: HistoryMonth) -> some View {
        let next = calendar.date(byAdding: .month, value: change, to: month.start)
        let label = change < 0 ? "Previous month" : "Next month"
        return Button(label, systemImage: change < 0 ? "chevron.backward" : "chevron.forward") {
            if let next { displayedDate = next }
        }
        .labelStyle(.iconOnly)
        .disabled(next.map { $0 > today } ?? true)
        .help(label)
    }

    private func dayButton(_ day: Date, hasSessions: Bool) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDate(day, inSameDayAs: today)
        return Button {
            select(day)
        } label: {
            Text(day, format: .dateTime.day())
                .font(.body.monospacedDigit().weight(isSelected || isToday ? .semibold : .regular))
                .offset(y: -1)
                .frame(width: 33, height: 33)
                .background {
                    if isSelected { Circle().fill(Color.accentColor.opacity(0.22)).padding(2) }
                    if isToday { Circle().strokeBorder(Color.accentColor, lineWidth: 1.5) }
                }
                .overlay(alignment: .bottom) {
                    if hasSessions {
                        Circle().fill(Color.accentColor).frame(width: 4, height: 4).padding(.bottom, 4)
                    }
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(day > today)
        .focused($focusedDay, equals: day)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month(.wide).day().year()))
        .accessibilityValue(
            [isToday ? "Today" : nil, hasSessions ? "Has sessions" : nil].compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func moveFocus(_ move: MoveCommandDirection) {
        guard let focusedDay else { return }
        let offset: Int
        switch move {
        case .left: offset = direction == .leftToRight ? -1 : 1
        case .right: offset = direction == .leftToRight ? 1 : -1
        case .up: offset = -7
        case .down: offset = 7
        default: return
        }
        guard let next = calendar.date(byAdding: .day, value: offset, to: focusedDay), next <= today else { return }
        displayedDate = next
        self.focusedDay = next
    }
}
