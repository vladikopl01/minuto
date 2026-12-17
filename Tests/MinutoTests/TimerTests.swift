import Foundation
import SwiftUI
import Testing
@testable import Minuto

@MainActor
@Test func sessionStatsKeepTheirHeightWhenThePopoverIsCompressed() throws {
    let record = SessionRecord(endedAt: .now, scheduledSeconds: 240, elapsedSeconds: 2)
    let renderer = ImageRenderer(content: SessionStats(totals: SessionTotals(records: [record])))
    let ideal = try #require(renderer.cgImage)

    renderer.proposedSize.height = 0
    let compressed = try #require(renderer.cgImage)
    #expect(compressed.height == ideal.height)
}

@MainActor
@Test(arguments: [1, 2])
func menuBarDigitsHaveEqualWidthsAcrossFormats(scale: CGFloat) throws {
    func width(_ time: String) throws -> CGFloat {
        let image = try #require(TimerMenuBarLabel.countdownImage(icon: .relay, time: time, scale: scale))
        return image.size.width
    }

    for (first, second) in [("59:52", "59:51"), ("2h 22m", "2h 11m"), ("122m", "121m"), ("52s", "51s")] {
        #expect(try width(first) == width(second))
    }
    #expect(try width("9m") < width("10m"))
}

@MainActor
@Test(arguments: [1, 2])
func pausingPreservesMenuBarSizeAndTint(scale: CGFloat) throws {
    let running = try #require(TimerMenuBarLabel.countdownImage(icon: .relay, time: "59:52", scale: scale))
    let resting = try #require(TimerMenuBarLabel.countdownImage(icon: .rest, time: "59:52", scale: scale))
    let paused = try #require(TimerMenuBarLabel.countdownImage(icon: .pause, time: "59:52", scale: scale))
    #expect(running.size == paused.size)
    #expect(resting.size == paused.size)
    #expect(running.isTemplate)
    #expect(resting.isTemplate)
    #expect(paused.isTemplate)
}

@Test func menuBarFormatsWakeWhenTheirDisplayedUnitChanges() {
    #expect(MenuBarTimeFormat.standard.label(for: 8_400) == "2h 20m")
    #expect(MenuBarTimeFormat.compact.label(for: 8_400) == "140m")
    #expect(MenuBarTimeFormat.clock.label(for: 8_400) == "2:20:00")

    for format in [MenuBarTimeFormat.standard, .compact] {
        #expect(format.nextChange(remainingSeconds: 8_425) == .seconds(8_399))
        #expect(format.label(for: 60) == "1m")
        #expect(format.nextChange(remainingSeconds: 60) == .seconds(59))
        #expect(format.label(for: 59) == "59s")
        #expect(format.nextChange(remainingSeconds: 59) == .seconds(58))
    }

    #expect(MenuBarTimeFormat.clock.nextChange(remainingSeconds: 8_425) == .seconds(8_424))
    #expect(MenuBarTimeFormat.clock.label(for: 59) == "00:59")
    #expect(TimerText.roundedUpSeconds(.milliseconds(54_100)) == 55)
}

@Test func finishTimeTracksExtensionsPausesAndChangesToTheWallClock() {
    let start = ClockReading()
    let date = Date(timeIntervalSince1970: 86_390)
    var run = TimerRun(duration: .seconds(60), pausesDuringSleep: true, at: start)
    let later = ClockReading(awake: start.awake.advanced(by: .milliseconds(1_500)))
    #expect(run.estimatedEnd(at: later, date: date.addingTimeInterval(1.5)) == date.addingTimeInterval(60))

    run.extend(by: .seconds(300))
    #expect(run.estimatedEnd(at: later, date: date.addingTimeInterval(1.5)) == date.addingTimeInterval(360))
    run.pause(at: later)
    let resumed = ClockReading(awake: later.awake.advanced(by: .seconds(90)))
    let resumedAt = date.addingTimeInterval(91.5)
    #expect(run.estimatedEnd(at: resumed, date: resumedAt) == nil)
    run.resume(pausesDuringSleep: false, at: resumed)
    #expect(run.estimatedEnd(at: resumed, date: resumedAt) == date.addingTimeInterval(450))
    #expect(run.estimatedEnd(at: resumed, date: resumedAt.addingTimeInterval(60)) == date.addingTimeInterval(510))
}

@Test func sleepPreferenceControlsWhichTimeCounts() {
    let start = ClockReading()
    let wake = ClockReading(awake: start.awake, continuous: start.continuous.advanced(by: .seconds(90)))
    let pauseOnSleep = TimerRun(duration: .seconds(60), pausesDuringSleep: true, at: start)
    let countSleep = TimerRun(duration: .seconds(60), pausesDuringSleep: false, at: start)

    #expect(pauseOnSleep.remaining(at: wake) == .seconds(60))
    #expect(countSleep.remaining(at: wake) == .zero)
}

@Test func changingSleepPreferencePreservesElapsedTime() {
    let start = ClockReading()
    var timer = TimerRun(duration: .seconds(120), pausesDuringSleep: true, at: start)
    let change = ClockReading(
        awake: start.awake.advanced(by: .seconds(25)),
        continuous: start.continuous.advanced(by: .seconds(45))
    )

    timer.changeSleepPreference(pausesDuringSleep: false, at: change)
    #expect(timer.elapsed(at: change) == .seconds(25))

    let wake = ClockReading(awake: change.awake, continuous: change.continuous.advanced(by: .seconds(15)))
    #expect(timer.elapsed(at: wake) == .seconds(40))
}

@Test func manuallyPausedTimeIsExcludedFromElapsedTime() {
    let start = ClockReading()
    var timer = TimerRun(duration: .seconds(1_800), pausesDuringSleep: true, at: start)
    let pause = ClockReading(awake: start.awake.advanced(by: .seconds(480)))
    let resume = ClockReading(awake: pause.awake.advanced(by: .seconds(300)))

    timer.pause(at: pause)
    #expect(timer.elapsed(at: resume) == .seconds(480))

    timer.resume(pausesDuringSleep: true, at: resume)
    let stop = ClockReading(awake: resume.awake.advanced(by: .seconds(720)))
    #expect(timer.elapsed(at: stop) == .seconds(1_200))
}

@MainActor
@Test func changingMenuBarFormatRefreshesTheLabelAndPreservesTheTimer() throws {
    let suite = "MinutoTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let directory = FileManager.default.temporaryDirectory.appending(path: suite)
    let store = SessionStore(url: directory.appending(path: "Sessions.json"))
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    let timer = TimerModel(defaults: defaults, store: store)
    #expect(timer.appearance == .system)
    #expect(timer.menuTime == nil)

    timer.durationInput = "140"
    timer.start()
    let running = try #require(timer.run)
    #expect(timer.menuTime?.contains("h") == true)

    timer.menuBarTimeFormat = .clock
    #expect(timer.run == running)
    #expect(timer.menuTime?.contains(":") == true)

    timer.pause()
    let paused = try #require(timer.run)
    let seconds = TimerText.roundedUpSeconds(paused.remaining())
    timer.menuBarTimeFormat = .compact
    #expect(timer.run == paused)
    #expect(timer.menuTime == MenuBarTimeFormat.compact.label(for: seconds))

    timer.stop()
    #expect(timer.menuTime == nil)
    timer.appearance = .dark

    let reopened = TimerModel(defaults: defaults, store: store)
    #expect(reopened.menuBarTimeFormat == .compact)
    #expect(reopened.appearance == .dark)
}

@MainActor
@Test func stoppingEarlySavesTheElapsedSessionAndLastStartedDuration() throws {
    let suite = "MinutoTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let directory = FileManager.default.temporaryDirectory.appending(path: suite)
    let store = SessionStore(url: directory.appending(path: "Sessions.json"))
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    let timer = TimerModel(defaults: defaults, store: store)
    #expect(timer.durationInput == "30")
    #expect(timer.pausesDuringSleep)

    let start = ClockReading()
    let stop = ClockReading(awake: start.awake.advanced(by: .seconds(1_200)))
    let endedAt = Date(timeIntervalSince1970: 1_800_000_000)
    timer.durationInput = "60"
    timer.start(at: start)
    timer.stop(at: stop, endedAt: endedAt)
    timer.durationInput = "40"
    timer.pausesDuringSleep = false

    let reopened = TimerModel(defaults: defaults, store: store)
    #expect(reopened.durationInput == "60")
    #expect(!reopened.pausesDuringSleep)
    #expect(reopened.run == nil)
    #expect(
        reopened.records == [
            SessionRecord(endedAt: endedAt, scheduledSeconds: 3_600, elapsedSeconds: 1_200, kind: .focus)
        ])
    #expect(SessionTotals(records: reopened.records, now: endedAt).today == 1_200)
}
