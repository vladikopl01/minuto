import Foundation
import SwiftUI
import Testing
import UserNotifications
@testable import Minuto

@MainActor
final class TimerControlTests {
    private let suite = "MinutoTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let store: SessionStore
    let timer: TimerModel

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

    @Test func focusAndBreaksWaitForTheUserToStartTheNextSession() throws {
        let start = ClockReading()
        timer.sessions.focusMinutes = 25
        timer.sessions.breakMinutes = 4
        timer.start(at: start)
        timer.stop(at: ClockReading(awake: start.awake.advanced(by: .seconds(60))))
        #expect(timer.selectedKind == .focus)
        #expect(timer.run == nil)

        timer.start(at: start)
        let end = ClockReading(awake: start.awake.advanced(by: .seconds(1_500)))
        timer.extend(by: 5, at: end)
        #expect(timer.run == nil)
        #expect(timer.selectedKind == .rest)
        #expect(timer.durationInput == "4")
        let focus = try #require(timer.records.last)
        #expect(focus.kind == .focus)
        #expect(
            TimerNotifications.request(for: focus).content.categoryIdentifier
                == TimerNotifications.focusCategory.identifier)
        #expect(TimerNotifications.focusCategory.actions.first?.title == "Start Break")

        timer.start(at: end)
        #expect(timer.run?.kind == .rest)
        #expect(timer.run?.duration == .seconds(240))
        timer.extend(by: 5, at: ClockReading(awake: end.awake.advanced(by: .seconds(240))))
        let rest = try #require(timer.records.last)
        #expect(rest.kind == .rest)
        #expect(TimerNotifications.request(for: rest).content.title == "Break complete")
        #expect(TimerNotifications.breakCategory.actions.first?.title == "Start Focus")
        #expect(
            TimerNotifications.request(for: rest).content.categoryIdentifier
                == TimerNotifications.breakCategory.identifier)
        #expect(timer.run == nil)
        #expect(timer.selectedKind == .focus)
        #expect(timer.durationInput == "25")

        let reopened = TimerModel(defaults: defaults, store: store)
        reopened.continueCycle(from: focus.notificationID, category: TimerNotifications.focusCategory.identifier)
        #expect(reopened.run == nil)
        reopened.durationInput = ""
        reopened.continueCycle(from: rest.notificationID, category: TimerNotifications.breakCategory.identifier)
        #expect(reopened.run?.kind == .focus)
        #expect(reopened.run?.duration == .seconds(1_500))
        reopened.stop()
        reopened.switchMode()
        #expect(reopened.durationInput == "4")
    }

    @Test func switchingModesKeepsBothEditsWithoutChangingSavedTimersOrStarting() {
        timer.durationInput = "60"
        timer.switchMode()
        #expect(timer.selectedKind == .rest)
        #expect(timer.durationInput == "15")

        timer.adjustDuration(by: 5)
        timer.switchMode()
        #expect(timer.selectedKind == .focus)
        #expect(timer.durationInput == "60")
        timer.switchMode()
        #expect(timer.selectedKind == .rest)
        #expect(timer.durationInput == "20")
        #expect(timer.run == nil)
        #expect(timer.sessions.focusMinutes == 30)
        #expect(timer.sessions.breakMinutes == 15)

        timer.start()
        timer.switchMode()
        #expect(timer.selectedKind == .rest)
        #expect(timer.run?.duration == .seconds(1_200))
        #expect(timer.sessions[presetsFor: .focus] == [15, 30, 60])
        #expect(timer.sessions[presetsFor: .rest] == [5, 15, 30])
    }

    @Test func switchingModesUsesFreshSettingsAndSkipsInvalidEdits() {
        timer.durationInput = "45"
        timer.switchMode()
        timer.sessions.focusMinutes = 25
        timer.durationInput = ""
        timer.switchMode()
        #expect(timer.durationInput == "25")
        timer.switchMode()
        #expect(timer.durationInput == "15")

        #expect(timer.selectedKind == .rest)
    }

    @Test func sessionControlsKeepOneRowAtPopoverWidth() throws {
        func size() throws -> CGSize {
            let renderer = ImageRenderer(content: SessionControls(timer: timer))
            renderer.proposedSize = ProposedViewSize(width: 276, height: 0)
            return try #require(renderer.nsImage).size
        }

        let focus = try size()
        #expect(focus.width == 276)
        timer.sessions.removePreset(15, for: .focus)
        timer.sessions.addPreset(90, for: .focus)
        #expect(try size() == focus)
        timer.switchMode()
        #expect(try size() == focus)
        for minutes in timer.sessions[presetsFor: .rest] { timer.sessions.removePreset(minutes, for: .rest) }
        #expect(try size() == focus)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func presetsAndSymbolsUseTheSystemAccentForFocusAndOrangeForBreak(scheme: ColorScheme) throws {
        for kind in [SessionKind.focus, .rest] {
            if timer.selectedKind != kind { timer.switchMode() }
            let renderer = ImageRenderer(
                content: SessionControls(timer: timer)
                    .environment(\.colorScheme, scheme)
                    // A distinct accent catches a hard-coded blue even on a Mac with the default accent.
                    .accentColor(.green)
            )
            renderer.proposedSize = ProposedViewSize(width: 276, height: 0)
            let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            let expected = try #require((kind.isBreak ? NSColor(.breakAccent) : .systemGreen).usingColorSpace(.sRGB))
            // Both defaults select the middle preset, opposite the mode symbol.
            let middle = image.pixelsWide / 2
            for half in [0..<middle, middle..<image.pixelsWide] {
                let hasModeColor = half.contains { x in
                    guard let color = image.colorAt(x: x, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB) else {
                        return false
                    }
                    // The preset is translucent and the symbol blends with the light or dark foreground.
                    return color.saturationComponent > 0.4 && abs(color.hueComponent - expected.hueComponent) < 0.04
                }
                #expect(hasModeColor, "Missing \(kind.title) color in columns \(half)")
            }
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func undoProgressKeepsTheStoppedSessionsColorAfterSwitchingModes(scheme: ColorScheme) throws {
        for kind in [SessionKind.focus, .rest] {
            timer.start()
            timer.stop()
            timer.switchMode()
            let stop = try #require(timer.undoableStop)
            let button = UndoStopButton(kind: stop.kind, deadline: stop.deadline, isVisible: false) {}
                .accentColor(.green)
                .background(scheme == .dark ? Color.black : Color.white)
                .environment(\.colorScheme, scheme)
            let image = NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: button).cgImage))
            // Sample the progress fill outside the Undo icon.
            let color = try #require(image.colorAt(x: 6, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB))
            let expected = try #require((kind.isBreak ? NSColor(.breakAccent) : .systemGreen).usingColorSpace(.sRGB))
            #expect(abs(color.hueComponent - expected.hueComponent) < 0.04)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [ColorSchemeContrast.standard, .increased])
    func breakActionMatchesTheOrangeAccentDespitePanelTint(scheme: ColorScheme, contrast: ColorSchemeContrast) throws {
        // A solid label gives us a foreground sample independent of font antialiasing.
        let button = Button(action: {}) {
            Rectangle().frame(width: 8, height: 8).frame(width: 100)
        }
        .buttonStyle(BreakActionStyle())
        .tint(.yellow)
        .environment(\.colorScheme, scheme)
        // SwiftUI exposes colorSchemeContrast as read-only. Override its backing value only in this render test.
        .environment(\._colorSchemeContrast, contrast)
        let renderer = ImageRenderer(content: button)
        renderer.colorMode = .nonLinear
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))

        func luminance(at x: Int, expectedRGB: [Int]) throws -> Float {
            let pixel = try #require(image.colorAt(x: x, y: image.pixelsHigh / 2))
            #expect(pixel.alphaComponent == 1)
            // colorAt returns the sRGB samples tagged as calibrated RGB.
            let channels = [pixel.redComponent, pixel.greenComponent, pixel.blueComponent]
            #expect(channels.map { Int(($0 * 255).rounded()) } == expectedRGB)
            let color = Color(.sRGB, red: pixel.redComponent, green: pixel.greenComponent, blue: pixel.blueComponent)
                .resolve(in: EnvironmentValues())
            return 0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue
        }

        let increased = scheme == .dark ? [183, 93, 17] : [189, 86, 0]
        let fill = try luminance(
            at: image.pixelsWide / 4, expectedRGB: contrast == .increased ? increased : [247, 130, 27])
        let label = try luminance(at: image.pixelsWide / 2, expectedRGB: [255, 255, 255])
        if contrast == .increased {
            #expect((max(fill, label) + 0.05) / (min(fill, label) + 0.05) >= 4.5)
        }
    }

    @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func modeIconsStayAnchoredWhenSelectionMoves(direction: LayoutDirection) throws {
        for kind in [SessionKind.focus, .rest] {
            for minutes in timer.sessions[presetsFor: kind] { timer.sessions.removePreset(minutes, for: kind) }
        }

        func iconBounds() throws -> [Range<Int>] {
            let renderer = ImageRenderer(
                content: SessionControls(timer: timer)
                    .environment(\.layoutDirection, direction)
                    .environment(\.colorScheme, .dark)
            )
            renderer.proposedSize = ProposedViewSize(width: 276, height: 0)
            renderer.scale = 2
            let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            // In dark mode only the symbols and title are more opaque than the highlight.
            let ink = (0..<image.pixelsWide).split { x in
                (0..<image.pixelsHigh).allSatisfy { y in
                    (image.colorAt(x: x, y: y)?.alphaComponent ?? 0) < 0.4
                }
            }
            return try [#require(ink.first), #require(ink.last)]
        }

        let focus = try iconBounds()
        timer.switchMode()
        let rest = try iconBounds()
        for (before, after) in zip(focus, rest) {
            // Allow one physical pixel for antialiasing when the symbol tint changes.
            #expect(abs(before.lowerBound - after.lowerBound) <= 1)
            #expect(abs(before.upperBound - after.upperBound) <= 1)
        }
    }

    @Test(arguments: [[7, 23, 45], [15, 30, 60], [20, 90], [5]])
    func eachModeRendersItsOwnSavedTimersInTheSamePlace(minutes: [Int]) throws {
        func savedTimers() throws -> (positions: [Range<Int>], coverage: [CGFloat]) {
            let renderer = ImageRenderer(content: SessionControls(timer: timer))
            renderer.proposedSize = ProposedViewSize(width: 276, height: 0)
            let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            // Separate the saved timers from the mode switch at the last gap in the row.
            let spans = (0..<image.pixelsWide).split { x in
                image.colorAt(x: x, y: image.pixelsHigh / 2)?.alphaComponent == 0
            }
            #expect(spans.count == minutes.count + 1)
            let width = try #require(spans.last?.first)
            let coverage = (0..<image.pixelsHigh).flatMap { y in
                (0..<width).map { x in image.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
            }
            return (Array(spans.dropLast()), coverage)
        }

        func replacePresets(_ kind: SessionKind, with values: [Int]) {
            for preset in timer.sessions[presetsFor: kind] { timer.sessions.removePreset(preset, for: kind) }
            for value in values { timer.sessions.addPreset(value, for: kind) }
        }

        replacePresets(.focus, with: minutes)
        replacePresets(.rest, with: Array([6, 18, 55].prefix(minutes.count)))
        timer.durationInput = "23"
        let focus = try savedTimers()
        timer.switchMode()
        timer.durationInput = "23"
        let other = try savedTimers()
        #expect(other.positions == focus.positions)
        #expect(zip(other.coverage, focus.coverage).contains { abs($0 - $1) > 0.1 })

        replacePresets(.rest, with: minutes)
        let rest = try savedTimers()
        #expect(rest.positions == focus.positions)
        #expect(rest.coverage.count == focus.coverage.count)
        // Core Text can round antialiased glyph edges differently across renders.
        let difference = zip(rest.coverage, focus.coverage).map { abs($0 - $1) }.max() ?? 0
        #expect(difference <= 2.0 / 255)
    }

    @Test func aBreakCanBeChosenFirstAndKeepsItsOwnDuration() throws {
        timer.switchMode()
        #expect(timer.durationInput == "15")
        #expect(timer.run == nil)
        timer.durationInput = "20"
        timer.toggleTimer()
        let run = try #require(timer.run)
        #expect(run.kind == .rest)
        #expect(run.duration == .seconds(1_200))
        #expect(timer.menuIcon == .rest)
        timer.switchMode()
        #expect(timer.selectedKind == .rest)
        timer.pause()
        timer.switchMode()
        #expect(timer.selectedKind == .rest)
        timer.resume()
        timer.sessions.removePreset(15, for: .rest)
        timer.sessions.addPreset(18, for: .rest)
        #expect(timer.run?.duration == .seconds(1_200))
        timer.extend(by: 5, at: ClockReading(awake: .now.advanced(by: .seconds(1_200))))
        let rest = try #require(timer.records.last)
        #expect(rest.kind == .rest)
        #expect(rest.elapsedSeconds == 1_200)
        #expect(timer.selectedKind == .focus)
        #expect(timer.run == nil)
        #expect(timer.durationInput == "30")
        #expect(
            TimerNotifications.request(for: rest).content.categoryIdentifier
                == TimerNotifications.breakCategory.identifier)
        let reopened = TimerModel(defaults: defaults, store: store)
        reopened.switchMode()
        #expect(reopened.durationInput == "20")
        #expect(reopened.sessions[presetsFor: .rest] == [5, 18, 30])
        reopened.continueCycle(from: rest.notificationID, category: TimerNotifications.breakCategory.identifier)
        #expect(reopened.run?.kind == .focus)
    }

    @Test func completedFocusOffersOneBreakAcrossLaunches() throws {
        let start = ClockReading()
        timer.start(at: start)
        timer.extend(by: 5, at: ClockReading(awake: start.awake.advanced(by: .seconds(1_800))))
        let record = try #require(timer.records.last)
        #expect(timer.selectedKind == .rest)
        #expect(timer.durationInput == "15")
        let reopened = TimerModel(defaults: defaults, store: store)
        reopened.continueCycle(from: record.notificationID, category: TimerNotifications.focusCategory.identifier)
        let rest = try #require(reopened.run)
        #expect(rest.kind == .rest)
        #expect(rest.duration == .seconds(900))
        reopened.continueCycle(from: record.notificationID, category: TimerNotifications.focusCategory.identifier)
        #expect(reopened.run == rest)
    }

    @Test func legacyTimerDurationSeedsFocusEvenWhenABreakIsSavedFirst() {
        // v0.0.2 stored a single duration before Focus and Break had separate settings.
        defaults.set(37, forKey: "lastUsedMinutes")
        let upgraded = TimerModel(defaults: defaults, store: store)
        #expect(upgraded.durationInput == "37")
        upgraded.switchMode()
        #expect(upgraded.durationInput == "15")
        upgraded.durationInput = "7"
        upgraded.start()
        upgraded.stop()

        let reopened = TimerModel(defaults: defaults, store: store)
        #expect(reopened.durationInput == "37")
        #expect(reopened.sessions.breakMinutes == 7)
        reopened.durationInput = "42"
        reopened.start()
        reopened.stop()
        #expect(TimerModel(defaults: defaults, store: store).durationInput == "42")
    }

    @Test func oldBreakDefaultChangesOnceAndNewFiveMinuteChoicesStick() {
        let data = Data(
            """
            {"focusMinutes":40,"breakMinutes":5,"goalMinutes":90,"goalEnabled":true,"presets":[20,40]}
            """.utf8)
        defaults.set(data, forKey: "sessionSettings")
        let upgraded = TimerModel(defaults: defaults, store: store)
        upgraded.switchMode()
        #expect(upgraded.durationInput == "15")
        #expect(upgraded.sessions[presetsFor: .rest] == [5, 15, 30])
        upgraded.durationInput = "5"
        upgraded.start()
        upgraded.stop()

        let reopened = TimerModel(defaults: defaults, store: store)
        #expect(reopened.sessions[presetsFor: .focus] == [20, 40])
        #expect(reopened.sessions.dailyGoal == 5_400)
        reopened.switchMode()
        #expect(reopened.durationInput == "5")
    }

    @Test func existingSessionPreferencesKeepTheirBreakAndPresets() {
        let data = Data(
            """
            {"focusEnabled":true,"focusMinutes":40,"breakMinutes":7,"goalMinutes":90,"goalEnabled":true,"presets":[20,40]}
            """.utf8)
        defaults.set(data, forKey: "sessionSettings")
        let reopened = TimerModel(defaults: defaults, store: store)
        #expect(reopened.durationInput == "40")
        #expect(reopened.sessions.dailyGoal == 5_400)
        #expect(reopened.sessions[presetsFor: .focus] == [20, 40])
        reopened.switchMode()
        #expect(reopened.durationInput == "7")
    }

    @Test func olderSettingsKeepTheFirstThreeTimersAndTheirGoal() {
        let data = Data(
            """
            {"focusEnabled":false,"focusMinutes":40,"breakMinutes":7,"longBreakMinutes":18,
             "goalMinutes":90,"goalEnabled":true,"presets":[7,23,45,60,90]}
            """.utf8)
        defaults.set(data, forKey: "sessionSettings")
        let reopened = TimerModel(defaults: defaults, store: store)
        #expect(reopened.selectedKind == .focus)
        #expect(reopened.sessions[presetsFor: .focus] == [7, 23, 45])
        reopened.switchMode()
        #expect(reopened.selectedKind == .rest)
        #expect(reopened.sessions[presetsFor: .rest] == [5, 15, 30])
        #expect(reopened.sessions.dailyGoal == 5_400)
        reopened.sessions.removePreset(23, for: .focus)
        reopened.sessions.addPreset(40, for: .focus)
        #expect(SessionSettings.load(from: defaults)[presetsFor: .focus] == [7, 40, 45])
    }

    @Test func updateWaitsForRunningOrPausedTimerAndInstallsOnlyOnce() {
        let updates = AppUpdates(timer: timer)
        var installs = 0
        #expect(!updates.postponeIfBusy { installs += 1 })
        timer.start()
        #expect(updates.postponeIfBusy { installs += 1 })
        timer.pause()
        updates.installIfIdle()
        timer.resume()
        updates.installIfIdle()
        #expect(installs == 0)
        timer.stop()
        updates.installIfIdle()
        updates.installIfIdle()
        #expect(installs == 1)
    }

    @Test(arguments: [SessionKind.focus, .rest])
    func savedTimersAreLimitedAndPersistIndependently(kind: SessionKind) {
        let otherTimers = timer.sessions[presetsFor: kind.nextSession]
        let original = timer.sessions[presetsFor: kind]
        timer.sessions.addPreset(25, for: kind)
        #expect(timer.sessions[presetsFor: kind] == original)
        timer.sessions.removePreset(15, for: kind)
        for minutes in [0, -1, 30, Int.max, 25] { timer.sessions.addPreset(minutes, for: kind) }
        let saved = SessionSettings.load(from: defaults)
        #expect(saved[presetsFor: kind] == (kind.isBreak ? [5, 25, 30] : [25, 30, 60]))
        #expect(saved[presetsFor: kind.nextSession] == otherTimers)
        for minutes in saved[presetsFor: kind] { timer.sessions.removePreset(minutes, for: kind) }
        let cleared = SessionSettings.load(from: defaults)
        #expect(cleared[presetsFor: kind].isEmpty)
        #expect(cleared[presetsFor: kind.nextSession] == otherTimers)
    }

    @Test func dailyGoalPersists() {
        #expect(timer.sessions.dailyGoal == nil)
        timer.sessions.goalMinutes = 90
        timer.sessions.goalEnabled = true
        #expect(SessionSettings.load(from: defaults).dailyGoal == 5_400)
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

    @Test(arguments: [SessionKind.focus, .rest])
    func repeatUsesTheFinishedModeAndExtendedDurationOnlyOnce(kind: SessionKind) throws {
        if kind == .rest { timer.switchMode() }
        let start = ClockReading()
        timer.durationInput = "1"
        timer.start(at: start)
        timer.extend(by: 5, at: start)
        timer.extend(by: 5, at: ClockReading(awake: start.awake.advanced(by: .seconds(360))))
        #expect(timer.selectedKind == kind.nextSession)
        #expect(timer.repeatableSession?.kind == kind)
        timer.repeatLastSession()
        let repeated = try #require(timer.run)
        #expect(repeated.kind == kind)
        #expect(repeated.duration == .seconds(360))
        #expect(timer.sessions.minutes(for: kind) == 1)
        #expect(timer.repeatableSession == nil)
        timer.repeatLastSession()
        #expect(timer.run == repeated)
        timer.stop()
        timer.repeatLastSession()
        #expect(timer.run == nil)
    }

    @Test func completionSoundPlaysOnceWithoutNotificationsAndCanBeMuted() async throws {
        var played: [CompletionSound] = []
        let model = TimerModel(defaults: defaults, store: store, playSound: { sound, _ in played.append(sound) })
        #expect(!model.notificationsEnabled)
        #expect(model.sound(for: .shared) == .off)
        await model.selectSound(.ping, for: .shared)
        #expect(TimerModel(defaults: defaults, store: store).sound(for: .shared) == .ping)
        let start = ClockReading()
        let end = ClockReading(awake: start.awake.advanced(by: .seconds(60)))
        model.durationInput = "1"
        model.start(at: start)
        model.stop(at: start)
        #expect(played.isEmpty)
        model.start(at: start)
        model.extend(by: 5, at: end)
        let record = try #require(model.records.last)
        #expect(TimerNotifications.request(for: record).content.sound == nil)
        #expect(played == [.ping])
        await model.selectSound(.off, for: .shared)
        model.durationInput = "1"
        model.start(at: start)
        model.extend(by: 5, at: end)
        #expect(model.didComplete)
        #expect(played == [.ping])
    }

    @Test func existingNotificationPreferenceSeedsSoundOnlyOnce() async {
        defaults.removeObject(forKey: "completionSound")
        defaults.set(true, forKey: "notificationsEnabled")
        let upgraded = TimerModel(defaults: defaults, store: store)
        #expect(upgraded.sound(for: .shared) == .notification)
        await upgraded.setNotificationsEnabled(false)
        #expect(TimerModel(defaults: defaults, store: store).sound(for: .shared) == .notification)
        await upgraded.selectSound(.off, for: .shared)
        defaults.set(true, forKey: "notificationsEnabled")
        #expect(TimerModel(defaults: defaults, store: store).sound(for: .shared) == .off)
    }

    @Test func historyCorrectionsRecalculateTotalsAndUndoPreservesNewSessions() throws {
        let now = Date.now
        let first = SessionRecord(endedAt: now, scheduledSeconds: 600, elapsedSeconds: 150)
        let second = SessionRecord(endedAt: now, scheduledSeconds: 300, elapsedSeconds: 300)
        try store.save([first, second])
        let model = TimerModel(defaults: defaults, store: store)
        let entry = SessionWeek.Entry(index: 0, record: first)
        model.editSession(entry, action: .changeType)
        model.editSession(entry, action: .delete)  // Ignore a stale menu action.
        #expect(SessionTotals(records: model.records, now: now).today == 300)
        #expect(SessionTotals(records: model.records, kind: .rest, now: now).today == 150)
        let week = try #require(SessionWeek(containing: now, records: model.records, now: now, calendar: .current))
        #expect(week.seconds == 300)
        #expect(week.breakSeconds == 150)
        #expect(try store.load() == model.records)
        model.editSession(.init(index: 1, record: second), action: .delete)
        #expect(SessionTotals(records: model.records).previous == nil)
        #expect(try store.load().count == 1)

        model.start()
        model.stop()
        let newest = try #require(model.records.last)
        model.undoHistoryEdit()
        #expect(model.records.map(\.kind) == [.rest, .focus, .focus])
        model.undoHistoryEdit()
        #expect(!model.canUndoHistoryEdit)
        #expect(model.records == [first, second, newest])
        #expect(try store.load() == model.records)
    }

    @Test func editingTheLastSessionClearsItsCompletionActions() throws {
        let start = ClockReading()
        timer.durationInput = "1"
        timer.start(at: start)
        timer.extend(by: 5, at: ClockReading(awake: start.awake.advanced(by: .seconds(60))))
        let record = try #require(timer.repeatableSession)
        let banner = TimerNotifications.request(for: record)
        timer.editSession(.init(index: 0, record: record), action: .changeType)
        #expect(timer.repeatableSession == nil)
        timer.continueCycle(from: banner.identifier, category: banner.content.categoryIdentifier)
        #expect(timer.run == nil)
        timer.undoHistoryEdit()
        timer.editSession(.init(index: 0, record: record), action: .delete)
        #expect(timer.records.isEmpty)
        #expect(timer.repeatableSession == nil)
        timer.continueCycle(from: banner.identifier, category: banner.content.categoryIdentifier)
        #expect(timer.run == nil)
        timer.undoHistoryEdit()
        #expect(timer.records == [record])
        #expect(timer.repeatableSession == record)
    }

    @Test func historyWriteFailuresPreserveTheRowAndUndoStack() throws {
        timer.start()
        timer.stop()
        let record = try #require(timer.records.first)
        let entry = SessionWeek.Entry(index: 0, record: record)
        try FileManager.default.removeItem(at: store.url)
        try FileManager.default.createDirectory(at: store.url, withIntermediateDirectories: false)
        timer.editSession(entry, action: .delete)
        #expect(timer.historyError != nil)
        #expect(timer.records == [record])
        #expect(!timer.canUndoHistoryEdit)
        try FileManager.default.removeItem(at: store.url)
        timer.editSession(entry, action: .delete)
        #expect(timer.historyError == nil)
        #expect(timer.canUndoHistoryEdit)
        #expect(try store.load().isEmpty)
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
        #expect(request.content.categoryIdentifier == TimerNotifications.focusCategory.identifier)
        let action = try #require(TimerNotifications.focusCategory.actions.last)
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
