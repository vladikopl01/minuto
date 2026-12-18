import Foundation
import SwiftUI
import Testing
@testable import Minuto

struct SessionHistoryTests {
    private var calendar: Calendar

    init() throws {
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        calendar.firstWeekday = 2
    }

    @Test func legacyTimersAndPartialFocusCountTowardGoalsWhileBreaksStaySeparate() throws {
        let data = Data(#"[{"endedAt":0,"scheduledSeconds":1800,"elapsedSeconds":900}]"#.utf8)
        var records = try JSONDecoder().decode([SessionRecord].self, from: data)
        let legacy = try #require(records.first)
        #expect(legacy.kind == .focus)
        let now = legacy.endedAt
        records.append(SessionRecord(endedAt: now, scheduledSeconds: 300, elapsedSeconds: 300, kind: .rest))
        records.append(SessionRecord(endedAt: now, scheduledSeconds: 900, elapsedSeconds: 720, kind: .rest))
        records.append(SessionRecord(endedAt: now, scheduledSeconds: 600, elapsedSeconds: 450, kind: .focus))
        records.append(SessionRecord(endedAt: now, scheduledSeconds: 60, elapsedSeconds: 60))
        let week = try #require(SessionWeek(containing: now, records: records, now: now, calendar: calendar))
        #expect(week.seconds == 1_410)
        #expect(week.breakSeconds == 1_020)
        let day = try #require(week.days.first { !$0.sessions.isEmpty })
        #expect(day.breakSeconds == 1_020)
        #expect(TimerText.goalProgress(focused: day.seconds, goal: 1_800) == "78%")
        #expect(week.sessionCount == 5)
        let totals = SessionTotals(records: records, now: now, calendar: calendar)
        #expect(totals.previous == 60)
        #expect(totals.today == 1_410)
        #expect(totals.allTime == 1_410)

        let breaks = SessionTotals(records: records, kind: .rest, now: now, calendar: calendar)
        #expect(breaks.previous == 720)
        #expect(breaks.today == 1_020)
        #expect(breaks.allTime == 1_020)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        let nextDay = SessionTotals(records: records, kind: .rest, now: tomorrow, calendar: calendar)
        #expect(nextDay.today == 0)
        #expect(nextDay.allTime == 1_020)
        #expect(SessionTotals(records: [legacy], kind: .rest).previous == nil)
    }

    @Test func goalCompletionOnlyReachesOneHundredPercentWhenMet() {
        #expect(TimerText.goalProgress(focused: 0, goal: 7_200) == "0%")
        #expect(TimerText.goalProgress(focused: 7_199, goal: 7_200) == "99%")
        #expect(TimerText.goalProgress(focused: 7_200, goal: 7_200) == "100%")
        #expect(TimerText.goalProgress(focused: 9_000, goal: 7_200) == "100%")
    }

    @Test(arguments: ["2026-03-29T00:00:00+01:00", "2026-10-25T00:00:00+02:00"])
    func totalsCountFromLocalMidnightUpToButExcludingTheNextMidnight(start: String) throws {
        let midnight = try Date(start, strategy: .iso8601)
        let next = try #require(calendar.date(byAdding: .day, value: 1, to: midnight))
        let times = [midnight.addingTimeInterval(-1), midnight, next.addingTimeInterval(-1), next]
        let records = zip(times, [10, 20, 30, 60]).map { date, seconds in
            SessionRecord(endedAt: date, scheduledSeconds: 60, elapsedSeconds: seconds)
        }
        let totals = SessionTotals(records: records, now: midnight, calendar: calendar)
        #expect(totals.today == 50)
        #expect(totals.allTime == 120)
    }

    @Test func earlierBuildsKeepTheirDurationsAndLabelsWhenAppendingNewSessions() throws {
        let data = Data(
            """
            [{"endedAt":0,"scheduledSeconds":1800,"elapsedSeconds":900,"kind":"focus","label":"Design"},
             {"endedAt":1,"scheduledSeconds":300,"elapsedSeconds":300,"kind":"rest"},
             {"endedAt":2,"scheduledSeconds":900,"elapsedSeconds":660,"kind":"longBreak"},
             {"endedAt":3,"scheduledSeconds":600,"elapsedSeconds":120,"kind":"timer"}]
            """.utf8)
        var records = try JSONDecoder().decode([SessionRecord].self, from: data)
        #expect(records.map(\.kind) == [.focus, .rest, .rest, .focus])
        #expect(records.map(\.elapsedSeconds) == [900, 300, 660, 120])
        #expect(SessionTotals(records: records).allTime == 1_020)
        records.append(SessionRecord(endedAt: .now, scheduledSeconds: 900, elapsedSeconds: 600, kind: .rest))
        let encoded = try JSONEncoder().encode(records)
        #expect(try JSONDecoder().decode([SessionRecord].self, from: encoded) == records)
        let saved = try #require(JSONSerialization.jsonObject(with: encoded) as? [[String: Any]])
        #expect(saved.first?["label"] as? String == "Design")
    }

    @Test func unrecognizedHistoryIsNotSilentlyCountedAsFocus() {
        let data = Data(#"[{"endedAt":0,"scheduledSeconds":600,"elapsedSeconds":300,"kind":"unknown"}]"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([SessionRecord].self, from: data) }
    }

    @Test func largeHistorySavesPreserveOrderAndLeaveThePreviousFileIntactOnFailure() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = SessionStore(url: url)
        defer { try? FileManager.default.removeItem(at: url) }

        var records = (0..<512).map { index in
            SessionRecord(
                endedAt: Date(timeIntervalSinceReferenceDate: Double(index)), scheduledSeconds: 600,
                elapsedSeconds: Int64(index), kind: index.isMultiple(of: 2) ? .focus : .rest)
        }
        let legacy = Data(#"{"endedAt":255,"scheduledSeconds":60,"elapsedSeconds":58,"label":"A],[\"B\" ☕️"}"#.utf8)
        records[255] = try JSONDecoder().decode(SessionRecord.self, from: legacy)
        try store.save(records)
        let saved = try Data(contentsOf: url)
        #expect(try JSONDecoder().decode([SessionRecord].self, from: saved) == records)

        let invalid = SessionRecord(
            endedAt: Date(timeIntervalSinceReferenceDate: .infinity), scheduledSeconds: 60, elapsedSeconds: 0)
        #expect(throws: EncodingError.self) { try store.save(records + [invalid]) }
        #expect(try Data(contentsOf: url) == saved)
    }

    @Test func historyFadesOnlyWhereMoreRowsAreAvailable() {
        func edges(at offset: CGFloat, height: CGFloat = 300) -> Edge.Set {
            SessionList.overflowingEdges(
                ScrollGeometry(
                    contentOffset: CGPoint(x: 0, y: offset),
                    contentSize: CGSize(width: 440, height: height),
                    contentInsets: EdgeInsets(),
                    containerSize: CGSize(width: 440, height: 100)
                )
            )
        }

        #expect(edges(at: 0, height: 80).isEmpty)
        #expect(edges(at: 0, height: 100).isEmpty)
        #expect(edges(at: 0) == .bottom)
        #expect(edges(at: 50) == .vertical)
        #expect(edges(at: 200) == .top)
        #expect(edges(at: -10) == .bottom)
        #expect(edges(at: 210) == .top)
    }

    @Test func weekSpanningNewYearCountsActualTimeOnTheEndDate() throws {
        let monday = try Date("2025-12-29T00:00:00+01:00", strategy: .iso8601)
        let newYear = try Date("2026-01-01T00:00:00+01:00", strategy: .iso8601)
        let nextMonday = try Date("2026-01-05T00:00:00+01:00", strategy: .iso8601)
        let early = SessionRecord(endedAt: newYear, scheduledSeconds: 1_800, elapsedSeconds: 70)
        let later = SessionRecord(endedAt: newYear.addingTimeInterval(600), scheduledSeconds: 300, elapsedSeconds: 300)
        let records = [
            SessionRecord(endedAt: monday, scheduledSeconds: 60, elapsedSeconds: 60),
            early, later,
            SessionRecord(endedAt: nextMonday, scheduledSeconds: 600, elapsedSeconds: 600),
        ]
        let week = try #require(SessionWeek(containing: newYear, records: records, now: nextMonday, calendar: calendar))

        #expect(week.days.count == 7)
        #expect(week.days.first?.date == monday)
        #expect(week.days.map(\.seconds) == [60, 0, 0, 370, 0, 0, 0])
        #expect(week.sessionCount == 3)
        #expect(week.seconds == 430)
        #expect(week.previous == nil)
        #expect(week.next == nextMonday)
        let day = try #require(week.days.first { $0.date == newYear })
        #expect(day.sessions.map(\.record) == [later, early])
        #expect(day.sessions.map(\.index) == [2, 1])
        #expect(day.seconds == SessionTotals(records: records, now: newYear, calendar: calendar).today)
    }

    @Test func sundayStartRespectsDaylightSavingAndLocalMidnight() throws {
        var calendar = calendar
        calendar.firstWeekday = 1
        let sunday = try Date("2026-03-29T00:00:00+01:00", strategy: .iso8601)
        let monday = try Date("2026-03-30T00:00:00+02:00", strategy: .iso8601)
        let records = [
            SessionRecord(endedAt: monday.addingTimeInterval(-1), scheduledSeconds: 60, elapsedSeconds: 60),
            SessionRecord(endedAt: monday, scheduledSeconds: 900, elapsedSeconds: 30),
        ]
        let week = try #require(SessionWeek(containing: monday, records: records, now: monday, calendar: calendar))
        #expect(week.days.first?.date == sunday)
        #expect(week.days.map(\.seconds) == [60, 30, 0, 0, 0, 0, 0])
        #expect(week.days.filter(\.isToday).map(\.date) == [monday])
        #expect(week.next == nil)
    }

    @Test func todayMovesAtLocalMidnightEvenWithoutANewSession() throws {
        let start = try Date("2026-12-17T00:00:00+01:00", strategy: .iso8601)
        let previous = start.addingTimeInterval(-1)
        let nextWeek = try #require(calendar.date(byAdding: .weekOfYear, value: 1, to: start))
        let records = [SessionRecord(endedAt: previous, scheduledSeconds: 120, elapsedSeconds: 120)]
        func markedDays(at now: Date) throws -> [Date] {
            let week = try #require(SessionWeek(containing: previous, records: records, now: now, calendar: calendar))
            return week.days.filter(\.isToday).map(\.date)
        }

        #expect(try markedDays(at: previous) == [calendar.startOfDay(for: previous)])
        #expect(try markedDays(at: start) == [start])
        #expect(try markedDays(at: nextWeek).isEmpty)
    }

    @Test func navigationCrossesEmptyWeeksAndStopsAtTheFirstRecordedWeek() throws {
        let first = try Date("2026-12-01T11:00:00+01:00", strategy: .iso8601)
        let today = try Date("2026-12-15T11:00:00+01:00", strategy: .iso8601)
        let records = [SessionRecord(endedAt: first, scheduledSeconds: 600, elapsedSeconds: 0)]

        func week(_ date: Date) throws -> SessionWeek {
            try #require(SessionWeek(containing: date, records: records, now: today, calendar: calendar))
        }

        let current = try week(today)
        #expect(current.next == nil)
        let empty = try week(#require(current.previous))
        #expect(empty.sessionCount == 0)
        #expect(empty.selectedDay(on: nil, calendar: calendar) == nil)
        let explicit = try Date("2026-12-10T18:00:00+01:00", strategy: .iso8601)
        #expect(empty.selectedDay(on: explicit, calendar: calendar)?.date == calendar.startOfDay(for: explicit))
        #expect(empty.next == current.days.first?.date)
        let oldest = try week(#require(empty.previous))
        #expect(oldest.previous == nil)
        #expect(oldest.next == empty.days.first?.date)
        #expect(oldest.sessionCount == 1)
        #expect(oldest.seconds == 0)
    }

    @Test func calendarSelectionKeepsTheChosenLocalDayEvenWhenItIsEmpty() throws {
        let monday = try Date("2026-03-29T22:15:00Z", strategy: .iso8601)
        let tuesday = try Date("2026-03-31T14:00:00+02:00", strategy: .iso8601)
        let wednesday = try Date("2026-04-01T10:00:00+02:00", strategy: .iso8601)
        let records = [
            SessionRecord(endedAt: monday, scheduledSeconds: 300, elapsedSeconds: 150, kind: .rest),
            SessionRecord(endedAt: wednesday, scheduledSeconds: 900, elapsedSeconds: 900),
        ]
        let week = try #require(SessionWeek(containing: monday, records: records, now: wednesday, calendar: calendar))
        #expect(week.selectedDay(on: nil, calendar: calendar)?.sessions.first?.index == 1)
        #expect(week.selectedDay(on: monday, calendar: calendar)?.sessions.first?.index == 0)
        let empty = try #require(week.selectedDay(on: tuesday, calendar: calendar))
        #expect(empty.date == calendar.startOfDay(for: tuesday))
        #expect(empty.sessions.isEmpty)
    }

    @Test func monthGridStartsOnTheLocalWeekdayAndMarksOnlyDaysInTheMonth() throws {
        let march = try Date("2026-03-01T00:00:00+01:00", strategy: .iso8601)
        let april = try Date("2026-04-01T00:00:00+02:00", strategy: .iso8601)
        let records = [march.addingTimeInterval(-1), march, april.addingTimeInterval(-1), april].map {
            SessionRecord(endedAt: $0, scheduledSeconds: 30, elapsedSeconds: 30, kind: .rest)
        }
        let grid = try #require(HistoryMonth(containing: march, records: records, calendar: calendar))
        #expect(grid.weekdays.first == calendar.shortStandaloneWeekdaySymbols[1])
        #expect(grid.dates.firstIndex(of: march) == 6)
        let last = calendar.startOfDay(for: april.addingTimeInterval(-1))
        #expect(grid.dates.firstIndex(of: last) == 36)
        #expect(grid.sessionDays == [march, last])

        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        let shifted = try #require(HistoryMonth(containing: last, records: records, calendar: sundayFirst))
        #expect(shifted.dates.first == march)
        #expect(shifted.weekdays.first == calendar.shortStandaloneWeekdaySymbols[0])
        #expect(shifted.sessionDays == grid.sessionDays)
    }

    @MainActor
    @Test func shareButtonMatchesNativeSizingInTheHistoryToolbar() throws {
        // The toolbar supplies the glass height. Measuring the button alone misses a stretched background.
        func toolbarSize(of button: some View) throws -> CGSize {
            let content = Color.clear.frame(width: 560, height: 480).toolbar { button }
            let window = NSWindow(contentViewController: NSHostingController(rootView: content))
            window.toolbarStyle = .unified
            window.layoutIfNeeded()
            return try #require(window.toolbar?.items.first?.view?.bounds.size)
        }

        let native = try toolbarSize(of: Button("Share", systemImage: "square.and.arrow.up") {})
        let share = HistoryShareButton(csv: HistoryCSV(records: [], timeZone: .gmt)) {}
        #expect(native.width > 0)
        #expect(try toolbarSize(of: share) == native)
    }

    @Test func csvPreservesEverySessionAndDistinguishesTheRepeatedHourAtDaylightSavingTime() async throws {
        let summer = try Date("2026-10-25T02:05:12+02:00", strategy: .iso8601).addingTimeInterval(0.125)
        let winter = summer.addingTimeInterval(3_600)
        let records = [
            SessionRecord(endedAt: summer, scheduledSeconds: 1_800, elapsedSeconds: 1_800),
            SessionRecord(endedAt: winter, scheduledSeconds: 600, elapsedSeconds: 75, kind: .rest),
            SessionRecord(endedAt: winter, scheduledSeconds: 60, elapsedSeconds: 0),
        ]
        let csv = HistoryCSV(records: records, timeZone: calendar.timeZone)
        let expected =
            [
                "ended_at,mode,status,scheduled_seconds,elapsed_seconds",
                "2026-10-25T02:05:12.125+02:00,Focus,Completed,1800,1800",
                "2026-10-25T02:05:12.125+01:00,Break,Stopped early,600,75",
                "2026-10-25T02:05:12.125+01:00,Focus,Stopped early,60,0",
            ].joined(separator: "\r\n") + "\r\n"
        let exported = try await csv.exported(as: .commaSeparatedText)
        #expect(exported == Data(expected.utf8))
        let provider = csv.itemProvider()
        #expect(provider.suggestedName == HistoryCSV.filename)
        let shared: Data = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .commaSeparatedText) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
        #expect(shared == exported)
    }

    @Test func csvEscapesQuotedAndMultilineFields() {
        let row = HistoryCSV.row(["", "Notes, café", "a \"quote\"", "one\r\ntwo"])
        #expect(row == ",\"Notes, café\",\"a \"\"quote\"\"\",\"one\r\ntwo\"\r\n")
    }
}
