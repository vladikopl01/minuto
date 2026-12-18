import Foundation
import Testing
import UserNotifications
@testable import Minuto

private extension ClockReading {
    func after(_ seconds: Int) -> Self {
        .init(awake: awake.advanced(by: .seconds(seconds)), continuous: continuous.advanced(by: .seconds(seconds)))
    }
}

@Test func focusDeadlineUsesTheNextLocalMinuteAcrossClockChanges() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
    let formatter = ISO8601DateFormatter()
    let time = try #require(formatter.date(from: "2026-01-01T01:30:45Z"))  // 02:30 local
    let spring = try #require(formatter.date(from: "2026-03-29T00:50:00Z"))
    let fall = try #require(formatter.date(from: "2026-10-25T00:50:00Z"))
    // Spring skips to 03:00. In autumn there is a second 02:30.
    #expect(
        FocusDeadline(time, calendar: calendar).next(after: spring, calendar: calendar)
            == spring.addingTimeInterval(600))
    #expect(
        FocusDeadline(time, calendar: calendar).next(after: fall, calendar: calendar) == fall.addingTimeInterval(2_400))
    #expect(
        FocusDeadline(time, calendar: calendar).next(after: time, calendar: calendar) == time.addingTimeInterval(86_355)
    )
}

extension TimerControlTests {
    @Test func openingThePopoverCatchesUpAndKeepsTheSameDeadline() throws {
        let start = ClockReading().after(-15)
        timer.start(at: start)
        let run = try #require(timer.run)
        timer.isPopoverVisible = true
        #expect(run.elapsed(at: timer.popoverTime) >= .seconds(15))
        #expect(timer.menuTime == "29m")
        #expect(timer.run == run)
        timer.pause()
        let paused = try #require(timer.run)
        timer.isPopoverVisible = false
        timer.isPopoverVisible = true
        #expect(timer.run == paused)
        #expect(paused.deadline == nil)
    }

    @Test func appendingToALargeHistoryPreservesOlderSessionsThroughEditsAndUndo() throws {
        let earlier = SessionRecord(endedAt: .distantPast, scheduledSeconds: 120, elapsedSeconds: 90)
        let saved = Array(repeating: earlier, count: 500)
        try store.save(saved)
        let model = TimerModel(defaults: defaults, store: store)
        let start = ClockReading()
        model.start(at: start)
        model.stop(at: start.after(10))
        let first = try #require(model.records.last)
        #expect(try store.load() == saved + [first])

        model.editSession(.init(index: 0, record: earlier), action: .delete)
        model.switchMode()
        model.start(at: start.after(12))
        model.stop(at: start.after(20))
        let second = try #require(model.records.last)
        #expect(second.kind == .rest)
        #expect(try store.load() == Array(saved.dropFirst()) + [first, second])
        model.undoHistoryEdit()
        #expect(try store.load() == saved + [first, second])
    }

    @Test func failedHistoryReadPreservesTheFileAndRetriesAllPendingSessions() throws {
        let invalid = Data("[{".utf8)
        try invalid.write(to: store.url)
        let model = TimerModel(defaults: defaults, store: store)
        let start = ClockReading()
        model.start(at: start)
        model.stop(at: start.after(4))
        #expect(model.historyError != nil)
        #expect(try Data(contentsOf: store.url) == invalid)

        let earlier = SessionRecord(endedAt: .distantPast, scheduledSeconds: 60, elapsedSeconds: 60)
        let saved = Array(repeating: earlier, count: 500)
        try store.save(saved)
        model.start(at: start.after(5))
        model.stop(at: start.after(12))
        #expect(model.historyError == nil)
        #expect(model.records.suffix(2).map(\.elapsedSeconds) == [4, 7])
        #expect(Array(model.records.dropLast(2)) == saved)
        #expect(try store.load() == model.records)
    }

    @Test func retryAfterAFailedWriteIncludesEveryUnsavedSession() throws {
        let earlier = SessionRecord(endedAt: .distantPast, scheduledSeconds: 60, elapsedSeconds: 60)
        let saved = Array(repeating: earlier, count: 500)
        try store.save(saved)
        let model = TimerModel(defaults: defaults, store: store)
        #expect(model.records == saved)
        let start = ClockReading()
        try FileManager.default.removeItem(at: store.url)
        try FileManager.default.createDirectory(at: store.url, withIntermediateDirectories: false)
        model.start(at: start)
        model.stop(at: start.after(10))
        #expect(model.historyError != nil)
        try FileManager.default.removeItem(at: store.url)
        try store.save(saved)
        model.start(at: start.after(20))
        model.stop(at: start.after(40))
        #expect(model.historyError == nil)
        #expect(model.records.count == saved.count + 2)
        #expect(model.records.suffix(2).map(\.elapsedSeconds) == [10, 20])
        #expect(try store.load() == model.records)
    }

    @Test(arguments: [SessionKind.focus, .rest])
    func liveTotalsFollowTheActiveModeAndFreezeOnPause(kind: SessionKind) {
        let date = Calendar.current.startOfDay(for: .now)
        let records = [
            SessionRecord(endedAt: date.addingTimeInterval(-60), scheduledSeconds: 120, elapsedSeconds: 90, kind: kind),
            SessionRecord(endedAt: date, scheduledSeconds: 60, elapsedSeconds: 60, kind: kind),
        ]
        let saved = SessionTotals(records: records, kind: kind, now: date)
        let start = ClockReading()
        var run = TimerRun(duration: .seconds(300), pausesDuringSleep: true, at: start, kind: kind)
        func totals(at seconds: Int) -> SessionTotals {
            saved.including(run, at: start.after(seconds), date: date)
        }
        #expect(totals(at: 0).today == 60)
        #expect(totals(at: 7).today == 67)
        #expect(totals(at: 7).allTime == 157)
        #expect(totals(at: 7).previous == 60)
        run.pause(at: start.after(10))
        #expect(totals(at: 130).allTime == 160)
        #expect(totals(at: 130).today == 70)
        run.resume(pausesDuringSleep: true, at: start.after(130))
        #expect(totals(at: 131).today == 71)
        #expect(saved.allTime == 150)
    }

    @Test func focusUntilEndsAtTheChosenMinuteAndPreservesSavedDuration() throws {
        let start = ClockReading()
        let midnight = Calendar.current.startOfDay(for: .now)
        let date = midnight.addingTimeInterval(-15.25)
        timer.focusUntil = FocusDeadline(midnight.addingTimeInterval(22))
        timer.start(at: start, date: date)
        let run = try #require(timer.run)
        #expect(run.duration == .milliseconds(15_250))
        #expect(run.estimatedEnd(at: start, date: date) == midnight)
        #expect(timer.focusUntil == nil)
        timer.stop(at: start.after(16), endedAt: midnight)
        let completed = try #require(timer.repeatableSession)
        #expect(completed.scheduledSeconds == 16)
        #expect(TimerNotifications.request(for: completed).content.body.contains("16"))
        timer.repeatLastSession()
        #expect(timer.run?.duration == .seconds(16))
        #expect(timer.sessions.focusMinutes == 30)
    }

    @Test(arguments: [SessionKind.focus, .rest])
    func extraTimeContinuesTheLastSessionOnceAcrossLaunches(kind: SessionKind) throws {
        timer.extraTimeMinutes = 7
        let category = TimerNotifications.category(for: kind, extraMinutes: timer.extraTimeMinutes)
        let button = try #require(category.actions.first { $0.title == "+7 min" })
        #expect(button.options.contains(.authenticationRequired))
        let record = SessionRecord(endedAt: .now, scheduledSeconds: 600, elapsedSeconds: 600, kind: kind)
        try store.save([record])
        let model = TimerModel(defaults: defaults, store: store)
        let start = ClockReading()
        func click(at now: ClockReading) {
            model.handleNotification(
                button.identifier, from: record.notificationID, category: category.identifier, at: now)
        }
        click(at: start)
        click(at: start.after(30))
        let run = try #require(model.run)
        #expect(run.kind == kind)
        #expect(run.elapsed(at: start) == .seconds(600))
        #expect(run.remaining(at: start) == .seconds(420))
        #expect(try store.load() == [record])
        let saved = SessionTotals(records: model.records, kind: kind, now: record.endedAt)
        let totals = saved.including(run, at: start.after(60), date: record.endedAt)
        #expect(totals.today == 660)
        #expect(totals.allTime == 660)
        #expect(totals.previous == 600)

        model.stop(at: start.after(60))
        #expect(model.records.count == 1)
        #expect(model.records.last?.elapsedSeconds == 660)
        model.undoStop(at: start.after(65))
        #expect(try store.load() == [record])
        #expect(model.run?.remaining(at: start.after(65)) == .seconds(360))
        model.stop(at: start.after(425), endedAt: record.endedAt.addingTimeInterval(425))
        #expect(model.records.count == 1)
        #expect(model.repeatableSession?.elapsedSeconds == 1_020)
        #expect(SessionTotals(records: model.records, kind: kind).allTime == 1_020)
        #expect(try store.load() == model.records)
        #expect(model.sessions == SessionSettings())
        click(at: start.after(426))
        #expect(model.run == nil)
    }

    @Test func disabledChangedAndStaleExtraTimeActionsAreIgnored() throws {
        let record = SessionRecord(endedAt: .now, scheduledSeconds: 60, elapsedSeconds: 60)
        try store.save([record])
        let model = TimerModel(defaults: defaults, store: store)
        #expect(model.extraTimeEnabled && model.extraTimeMinutes == 5)
        let category = TimerNotifications.category(for: .focus, extraMinutes: 5)
        let button = try #require(category.actions.first { $0.title == "+5 min" })
        let standard = TimerNotifications.category(for: .focus)
        #expect(!standard.actions.contains { $0.identifier == button.identifier })
        model.extraTimeEnabled = false
        model.handleNotification(button.identifier, from: record.notificationID, category: category.identifier)
        #expect(model.run == nil)
        #expect(!TimerModel(defaults: defaults, store: store).extraTimeEnabled)
        model.extraTimeEnabled = true
        model.extraTimeMinutes = 10
        model.extraTimeMinutes = 0
        #expect(model.extraTimeMinutes == 10)
        model.handleNotification(button.identifier, from: record.notificationID, category: category.identifier)
        #expect(model.run == nil)
        model.extraTimeMinutes = 5
        model.editSession(.init(index: 0, record: record), action: .changeType)
        model.handleNotification(button.identifier, from: record.notificationID, category: category.identifier)
        #expect(model.run == nil)
    }

    @Test func aHistoryCorrectionDuringExtraTimeSurvivesItsCompletion() throws {
        let record = SessionRecord(endedAt: .now, scheduledSeconds: 60, elapsedSeconds: 60)
        try store.save([record])
        let model = TimerModel(defaults: defaults, store: store)
        let start = ClockReading()
        model.addExtraTime(
            from: record.notificationID, category: TimerNotifications.focusCategory.identifier, at: start)
        model.editSession(.init(index: 0, record: record), action: .changeType)
        model.stop(at: start.after(300))
        #expect(model.records.map(\.kind) == [.rest, .focus])
        #expect(model.records.map(\.elapsedSeconds) == [60, 300])
        model.undoHistoryEdit()
        #expect(try store.load().map(\.elapsedSeconds) == [60, 300])
    }

    @Test func undoStopPreservesPauseAndExcludesTheInterruption() throws {
        timer.switchMode()
        let start = ClockReading()
        timer.start(at: start)
        timer.stop(at: start.after(90))
        #expect(timer.canUndoStop)
        timer.switchMode()
        timer.undoStop(at: start.after(95))
        #expect(timer.run?.kind == .rest)
        #expect(timer.run?.remaining(at: start.after(95)) == .seconds(810))
        #expect(try store.load().isEmpty)
        #expect(!timer.canUndoStop)
        timer.pause()
        let paused = timer.run
        timer.stop()
        timer.undoStop()
        #expect(timer.run == paused)
        timer.setPaused(true, for: .lock)
        timer.resume()
        #expect(timer.run?.deadline == nil)
        timer.setPaused(false, for: .lock)
        #expect(timer.run?.deadline != nil)
    }

    @Test func stopUndoExpiresAndCannotOverrideNewTimersOrEdits() throws {
        let start = ClockReading()
        timer.start(at: start)
        timer.stop(at: start.after(1))
        timer.undoStop(at: start.after(10))
        #expect(!timer.canUndoStop)
        #expect(timer.run == nil)
        timer.start()
        timer.stop()
        timer.start()
        let newRun = timer.run
        timer.undoStop()
        #expect(timer.run == newRun)
        timer.stop()
        let record = try #require(timer.records.last)
        timer.editSession(.init(index: 2, record: record), action: .delete)
        #expect(!timer.canUndoStop)
        timer.undoStop()
        #expect(timer.run == nil)
        #expect(try store.load().count == 2)
    }

    @Test func dailyGoalCelebratesOnlyTheFirstRecordedFocusCrossingEachDay() throws {
        let start = ClockReading()
        let day = Calendar.current.startOfDay(for: .now)
        timer.sessions.goalEnabled = true
        timer.sessions.goalMinutes = 1
        timer.switchMode()
        timer.start(at: start)
        timer.stop(at: start.after(120), endedAt: day)
        #expect(!timer.celebratingGoal)
        timer.switchMode()
        for seconds in [35, 25, 60] {
            timer.start(at: start)
            timer.stop(at: start.after(seconds), endedAt: day)
            #expect(timer.celebratingGoal == (seconds == 25))
        }
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: day))
        timer.durationInput = "1"
        timer.start(at: start)
        timer.stop(at: start.after(60), endedAt: tomorrow)
        #expect(timer.celebratingGoal)
        #expect(timer.menuIcon == .goal)
        #expect(timer.didComplete)
    }
}
