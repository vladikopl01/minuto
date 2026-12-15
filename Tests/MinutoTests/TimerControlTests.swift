import Foundation
import Testing
import UserNotifications
@testable import Minuto

@MainActor
final class TimerControlTests {
    private let suite = "MinutoTests.\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let store: SessionStore
    private let timer: TimerModel

    init() throws {
        let name = suite
        defaults = try #require(UserDefaults(suiteName: name))
        store = SessionStore(url: FileManager.default.temporaryDirectory.appending(path: name))
        timer = TimerModel(defaults: defaults, store: store)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: store.url)
    }

    @Test(arguments: [true, false])
    func extendingPreservesElapsedTimeAndClock(pausesDuringSleep: Bool) throws {
        timer.pausesDuringSleep = pausesDuringSleep
        let start = ClockReading()
        timer.start(at: start)
        let later = ClockReading(
            awake: start.awake.advanced(by: .seconds(90)),
            continuous: start.continuous.advanced(by: .seconds(120)))
        timer.extend(by: 5, at: later)
        timer.extend(by: 10, at: later)
        let run = try #require(timer.run)
        let elapsed: Int64 = pausesDuringSleep ? 90 : 120
        #expect(run.elapsed(at: later) == .seconds(elapsed))
        #expect(run.remaining(at: later) == .seconds(2_700 - elapsed))
        #expect(timer.menuTime == "43m")
        #expect(timer.records.isEmpty)

        timer.extend(by: 30, at: later)
        #expect(timer.run?.remaining(at: later) == .seconds(4_500 - elapsed))
        #expect(timer.menuTime == "1h 13m")

        timer.stop(at: later)
        #expect(timer.records.last?.scheduledSeconds == 4_500)
        #expect(timer.records.last?.elapsedSeconds == elapsed)
        #expect(timer.durationInput == "30")
    }

    @Test func holdingTheShortcutTogglesOncePerPress() throws {
        let shortcut = GlobalHotKey(action: timer.toggleTimer)
        shortcut.keyChanged(pressed: false)
        #expect(timer.run == nil)
        shortcut.keyChanged(pressed: true)
        let running = try #require(timer.run)
        shortcut.keyChanged(pressed: true)
        shortcut.keyChanged(pressed: false)
        #expect(timer.run == running)
        shortcut.keyChanged(pressed: true)
        shortcut.keyChanged(pressed: true)
        #expect(timer.run?.deadline == nil)
        shortcut.keyChanged(pressed: false)
        shortcut.keyChanged(pressed: true)
        #expect(timer.run?.deadline != nil)
        #expect(timer.records.isEmpty)
    }

    @Test(arguments: [5, 10, 30])
    func extendingAPausedTimerAndResumingWhileLockedPreservePauseReasons(minutes: Int) throws {
        timer.durationInput = "15"
        timer.toggleTimer()
        #expect(timer.run?.duration == .seconds(900))
        timer.toggleTimer()
        let paused = try #require(timer.run)
        #expect(paused.deadline == nil)
        timer.extend(by: minutes)
        #expect(timer.run?.remaining() == paused.remaining() + .seconds(minutes * 60))
        #expect(timer.run?.deadline == nil)
        timer.setPaused(true, for: .lock)
        timer.toggleTimer()
        #expect(timer.run?.deadline == nil)
        timer.setPaused(false, for: .lock)
        #expect(timer.run?.deadline != nil)
        #expect(timer.records.isEmpty)
    }

    @Test func extensionsRespectTheMaximumDuration() {
        timer.durationInput = String(Int(Int32.max) / 60 - 5)
        timer.start()
        #expect(!timer.canExtend(by: 10))
        #expect(timer.canExtend(by: 5))
        timer.extend(by: 5)
        let extended = timer.run
        #expect(!timer.canExtend(by: 5))
        timer.extend(by: 10)
        #expect(timer.run == extended)
    }

    @Test func restartRepeatsTheCompletedSessionAcrossLaunchesAndIgnoresStaleAlerts() throws {
        let start = ClockReading()
        timer.start(at: start)
        timer.extend(by: 5, at: start)
        let end = ClockReading(awake: start.awake.advanced(by: .seconds(2_100)))
        // A click at the deadline should complete the session exactly once.
        timer.extend(by: 10, at: end)
        #expect(timer.run == nil)
        #expect(timer.didComplete)
        let record = try #require(timer.records.last)
        let request = TimerNotifications.request(for: record)
        #expect(request.content.categoryIdentifier == TimerNotifications.category.identifier)
        let action = try #require(TimerNotifications.category.actions.first)
        #expect(action.identifier == TimerNotifications.restartAction)
        #expect(action.title == "Repeat")

        let reopened = TimerModel(defaults: defaults, store: store)
        reopened.restart(from: request.identifier)
        let repeated = try #require(reopened.run)
        #expect(repeated.duration == .seconds(2_100))
        reopened.restart(from: request.identifier)
        #expect(reopened.run == repeated)
        reopened.stop()
        reopened.restart(from: request.identifier)
        #expect(reopened.run == nil)
        #expect(reopened.durationInput == "30")
        #expect(TimerModel(defaults: defaults, store: store).durationInput == "30")
    }
}
