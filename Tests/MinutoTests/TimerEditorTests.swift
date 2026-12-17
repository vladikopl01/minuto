import SwiftUI
import Testing
@testable import Minuto

extension TimerControlTests {
    @Test func extraTimeKeepsItsSingleLineHeightInATallSettingsWindow() {
        let row = NSHostingController(
            rootView: MinuteSetting(title: "Extra time", value: .constant(5), range: TimerModel.extraTimeRange))
        let normal = row.sizeThatFits(in: CGSize(width: 420, height: 32))
        let expanded = row.sizeThatFits(in: CGSize(width: 420, height: 160))
        #expect(normal.height > 0)
        #expect(expanded.height == normal.height)
    }

    @Test func focusUntilRejectsIncompleteOrInvalidClockFieldsAtStart() throws {
        let today = Calendar.current.startOfDay(for: .now)
        timer.focusUntil = FocusDeadline(today)
        for (hours, minutes) in [("", "30"), ("9", ""), ("24", "00"), ("23", "60"), ("2x", "00"), ("001", "0")] {
            timer.focusUntil?.hours = hours
            timer.focusUntil?.minutes = minutes
            timer.start(date: today)
            #expect(timer.run == nil)
        }
        timer.focusUntil?.hours = "9"
        timer.focusUntil?.minutes = "07"
        timer.adjustDuration(by: 60, date: today)
        #expect(timer.focusUntil?.hours == "10")
        #expect(timer.focusUntil?.minutes == "07")
        timer.start(date: today)
        let run = try #require(timer.run)
        #expect(run.kind == .focus)
    }

    @Test func editingTheFinishTimeAndStartingKeepThePopoverSizeStable() {
        let popover = TimerPopover(timer: timer, updates: AppUpdates(timer: timer))
        let host = NSHostingView(rootView: popover.fixedSize(horizontal: false, vertical: true))
        let idleSize = host.fittingSize
        timer.focusUntil = FocusDeadline(Date.now.addingTimeInterval(300))
        #expect(host.fittingSize == idleSize)

        // Keep the same host alive as the time fields leave the view hierarchy.
        timer.start()
        #expect(host.fittingSize == idleSize)
        timer.pause()
        #expect(host.fittingSize == idleSize)
        timer.stop()
        #expect(host.fittingSize == idleSize)
        timer.undoStop()
        #expect(host.fittingSize == idleSize)
    }

    @Test func adjustingTheFinishTimeCrossesMidnightWithoutChangingTheDurationDraft() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 10, hour: 23, minute: 55)))
        let midnight = now.addingTimeInterval(300)
        timer.durationInput = "1"
        timer.focusUntil = FocusDeadline(midnight.addingTimeInterval(-60))

        timer.adjustDuration(by: 1, date: now)
        #expect(timer.focusUntil?.next(after: now) == midnight)
        timer.adjustDuration(by: 5, date: now)
        #expect(timer.focusUntil?.next(after: now) == midnight.addingTimeInterval(300))
        timer.adjustDuration(by: -5, date: now)
        timer.adjustDuration(by: -1, date: now)
        #expect(timer.focusUntil?.next(after: now) == midnight.addingTimeInterval(-60))
        #expect(timer.durationInput == "1")
        #expect(timer.sessions.focusMinutes == 30)

        timer.switchMode()
        #expect(timer.focusUntil == nil)
        timer.adjustDuration(by: 1, date: now)
        #expect(timer.inputMinutes == 16)
    }
}
