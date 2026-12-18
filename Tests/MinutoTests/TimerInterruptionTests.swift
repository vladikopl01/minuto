import AppKit
import Testing
@testable import Minuto

@MainActor
struct TimerInterruptionTests {
    private let locked = Notification.Name("com.apple.screenIsLocked")
    private let unlocked = Notification.Name("com.apple.screenIsUnlocked")

    @Test(arguments: [SessionKind.focus, .rest])
    func menuIconFollowsPausesAndCompletion(kind: SessionKind) throws {
        try withTimer { timer in
            #expect(timer.menuIcon == .relay)
            timer.pause()
            #expect(timer.menuIcon == .pause)
            timer.resume()
            #expect(timer.menuIcon == .relay)
            timer.stop()
            #expect(timer.menuIcon == .relay)

            // A lock arriving just after the deadline must show completion, not pause.
            if kind == .rest { timer.switchMode() }
            timer.durationInput = "1"
            timer.start(at: ClockReading(awake: .now.advanced(by: .seconds(-61))))
            timer.handleSystemEvent(Notification(name: locked))
            timer.handleSystemEvent(Notification(name: unlocked))
            #expect(timer.menuIcon == .bell)
            timer.start()
            #expect(timer.menuIcon == (kind == .focus ? .rest : .relay))
        }
    }

    @Test func wakingWhileLockedKeepsRemainingTimeFrozen() throws {
        try withTimer { timer in
            timer.handleSystemEvent(Notification(name: NSWorkspace.willSleepNotification))
            let paused = try #require(timer.run)
            #expect(paused.deadline == nil)

            timer.handleSystemEvent(Notification(name: locked))
            timer.handleSystemEvent(Notification(name: NSWorkspace.didWakeNotification))
            let now = ClockReading()
            let later = ClockReading(
                awake: now.awake.advanced(by: .seconds(90)),
                continuous: now.continuous.advanced(by: .seconds(90)))
            #expect(timer.run?.remaining(at: later) == paused.remaining(at: now))
            #expect(timer.records.isEmpty)

            timer.handleSystemEvent(Notification(name: unlocked))
            #expect(timer.run?.deadline != nil)
        }
    }

    @Test func lockAlonePausesButUnlockRespectsManualPause() throws {
        try withTimer { timer in
            timer.handleSystemEvent(Notification(name: locked))
            #expect(timer.run?.deadline == nil)
            timer.handleSystemEvent(Notification(name: unlocked))
            #expect(timer.run?.deadline != nil)

            timer.pause()
            let paused = timer.run
            timer.handleSystemEvent(Notification(name: locked))
            timer.handleSystemEvent(Notification(name: NSWorkspace.willSleepNotification))
            timer.handleSystemEvent(Notification(name: unlocked))
            timer.handleSystemEvent(Notification(name: NSWorkspace.didWakeNotification))
            #expect(timer.run == paused)
            timer.resume()
            #expect(timer.run?.deadline != nil)
        }
    }

    @Test func disabledPreferenceCountsSleepAndLock() throws {
        try withTimer { timer in
            timer.pausesDuringSleep = false
            let running = timer.run
            timer.handleSystemEvent(Notification(name: locked))
            timer.handleSystemEvent(Notification(name: NSWorkspace.willSleepNotification))
            #expect(timer.run == running)
            timer.handleSystemEvent(Notification(name: NSWorkspace.didWakeNotification))
            timer.handleSystemEvent(Notification(name: unlocked))
            #expect(timer.run == running)
        }
    }

    @Test func continuousTimerCatchesUpOnWakeEvenWhenTheMenuWasShowingMinutes() throws {
        try withTimer { timer in
            timer.stop()
            timer.pausesDuringSleep = false
            timer.durationInput = "30"
            timer.start(at: ClockReading(continuous: .now.advanced(by: .seconds(-125))))
            timer.handleSystemEvent(Notification(name: NSWorkspace.willSleepNotification))
            timer.handleSystemEvent(Notification(name: NSWorkspace.didWakeNotification))
            #expect(timer.menuTime == "27m")
            timer.stop()

            timer.durationInput = "1"
            timer.start(at: ClockReading(continuous: .now.advanced(by: .seconds(-65))))
            timer.handleSystemEvent(Notification(name: NSWorkspace.willSleepNotification))
            timer.handleSystemEvent(Notification(name: NSWorkspace.didWakeNotification))
            #expect(timer.run == nil)
            #expect(timer.records.last?.elapsedSeconds == 60)
            #expect(timer.completionCount == 1)
        }
    }

    private func withTimer(_ test: (TimerModel) throws -> Void) throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let url = FileManager.default.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: url)
        }
        let timer = TimerModel(defaults: defaults, store: SessionStore(url: url))
        timer.start()
        try test(timer)
    }
}
