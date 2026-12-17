import AppKit
import Testing
import UserNotifications
@testable import Minuto

@MainActor
final class CompletionSoundTests {
    private let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Resources")
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MinutoTests.\(UUID().uuidString)")
    private let defaults: UserDefaults
    private let store: SessionStore

    init() throws {
        let suite = folder.lastPathComponent
        defaults = try #require(UserDefaults(suiteName: suite))
        store = SessionStore(url: folder.appending(path: "Sessions.json"))
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: folder.lastPathComponent)
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func macAndMinutoSoundsDecodeWithoutPlayingAudio() throws {
        let player = CompletionAudio(directory: folder, resources: resources)
        #expect(CompletionSound.macAlerts.count == 14)
        for choice in CompletionSound.originals + CompletionSound.macAlerts {
            let sound = try #require(player.load(choice, for: .shared), "Could not load \(choice.rawValue)")
            #expect(sound.duration > 0)
        }
    }

    @Test func customFileSurvivesMovingTheOriginalAndAnInvalidReplacement() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

        let source = folder.appending(path: "Morning bell.wav")
        try FileManager.default.copyItem(at: resources.appending(path: "Sounds/Relay.wav"), to: source)
        var previews: [CompletionSound] = []
        let timer = TimerModel(defaults: defaults, store: store, playSound: { sound, _ in previews.append(sound) })
        try await timer.importSound(from: source, for: .shared)
        #expect(timer.sound(for: .shared) == .custom)
        #expect(previews.isEmpty)
        try FileManager.default.removeItem(at: source)
        await timer.previewSound(for: .shared)
        #expect(previews == [.custom])
        let player = CompletionAudio(directory: folder)
        let duration = try #require(player.load(.custom, for: .shared)?.duration)
        #expect(duration > 0)

        let invalid = folder.appending(path: "Broken.wav")
        try Data("invalid audio".utf8).write(to: invalid)
        await #expect(throws: CocoaError.self) {
            try await timer.importSound(from: invalid, for: .shared)
        }
        let reopened = TimerModel(defaults: defaults, store: store)
        #expect(reopened.customSoundNames[.shared] == source.lastPathComponent)
        #expect(reopened.sound(for: .shared) == .custom)
        #expect(player.load(.custom, for: .shared)?.duration == duration)
    }

    @Test func separateSoundsFollowTheFinishedSessionAndKeepTheSharedChoice() async {
        defaults.set(CompletionSound.dusk.rawValue, forKey: "completionSound")
        let timer = TimerModel(defaults: defaults, store: store)
        #expect(!timer.separateSounds)
        timer.separateSounds = true
        #expect(timer.sound(for: .focus) == .dusk)
        #expect(timer.sound(for: .rest) == .dusk)
        await timer.selectSound(.ping, for: .focus)
        await timer.selectSound(.ripple, for: .rest)

        var played: [CompletionSound] = []
        let reopened = TimerModel(defaults: defaults, store: store, playSound: { sound, _ in played.append(sound) })
        #expect(reopened.separateSounds)
        finishSession(reopened)
        finishSession(reopened)
        #expect(played == [.ping, .ripple])
        reopened.separateSounds = false
        finishSession(reopened)
        #expect(played == [.ping, .ripple, .dusk])
        reopened.separateSounds = true
        await reopened.selectSound(.off, for: .focus)
        finishSession(reopened)
        finishSession(reopened)
        #expect(played == [.ping, .ripple, .dusk, .ripple])
    }

    @Test func customSoundsRemainIndependentAfterSplittingAnExistingImport() async throws {
        let relay = resources.appending(path: "Sounds/Relay.wav")
        let ripple = resources.appending(path: "Sounds/Ripple.wav")
        let dusk = resources.appending(path: "Sounds/Dusk.wav")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try FileManager.default.copyItem(at: relay, to: folder.appending(path: "CustomSound"))
        defaults.set("Custom", forKey: "completionSound")
        defaults.set("Morning bell.wav", forKey: "customSoundName")

        let timer = TimerModel(defaults: defaults, store: store)
        timer.separateSounds = true
        try await timer.importSound(from: ripple, for: .rest)
        timer.separateSounds = false
        try await timer.importSound(from: dusk, for: .shared)
        timer.separateSounds = true

        var slots: [SoundSlot] = []
        let reopened = TimerModel(defaults: defaults, store: store, playSound: { _, slot in slots.append(slot) })
        #expect(reopened.customSoundNames == [.shared: "Dusk.wav", .focus: "Morning bell.wav", .rest: "Ripple.wav"])
        await reopened.previewSound(for: .rest)
        await reopened.previewSound(for: .focus)
        finishSession(reopened)
        finishSession(reopened)
        #expect(slots == [.rest, .focus, .focus, .rest])

        let player = CompletionAudio(directory: folder)
        for (slot, source) in [(SoundSlot.shared, dusk), (.focus, relay), (.rest, ripple)] {
            #expect(reopened.sound(for: slot) == .custom)
            #expect(try Data(contentsOf: player.customFile(for: slot)) == Data(contentsOf: source))
            #expect(player.load(.custom, for: slot) != nil)
        }
    }

    @Test func missingSharedFileDoesNotPreventChoosingSeparateSounds() async {
        defaults.set("Custom", forKey: "completionSound")
        defaults.set("Missing.wav", forKey: "customSoundName")
        let timer = TimerModel(defaults: defaults, store: store)
        timer.separateSounds = true
        #expect(timer.soundMessage != nil)
        #expect(timer.sound(for: .rest) == .off)
        await timer.selectSound(.ping, for: .focus)
        #expect(timer.soundMessage == nil)
        #expect(timer.sound(for: .focus) == .ping)
        #expect(timer.sound(for: .shared) == .custom)
    }

    @Test(arguments: [true, false])
    func notificationToneNeverAlsoPlaysLocally(banners: Bool) async {
        defaults.set(banners, forKey: "notificationsEnabled")
        defaults.set(CompletionSound.notification.rawValue, forKey: "completionSound")
        var played: [CompletionSound] = []
        let timer = TimerModel(defaults: defaults, store: store, playSound: { sound, _ in played.append(sound) })
        timer.separateSounds = true
        await timer.selectSound(.ping, for: .rest)
        finishSession(timer)
        #expect(played.isEmpty)
        finishSession(timer)
        #expect(played == [.ping])
    }

    private func finishSession(_ timer: TimerModel) {
        let start = ClockReading()
        timer.durationInput = "1"
        timer.start(at: start)
        timer.extend(by: 5, at: ClockReading(awake: start.awake.advanced(by: .seconds(60))))
    }

    @Test func notificationSoundCanAccompanyABannerOrPlayOnItsOwn() {
        let record = SessionRecord(endedAt: .now, scheduledSeconds: 60, elapsedSeconds: 60)
        let silent = TimerNotifications.request(for: record)
        let audible = TimerNotifications.request(for: record, defaultSound: true)
        let soundOnly = TimerNotifications.soundOnly(identifier: record.notificationID)
        #expect(TimerNotifications.presentationOptions(for: silent.content) == .banner)
        #expect(TimerNotifications.presentationOptions(for: audible.content) == [.banner, .sound])
        #expect(audible.content.categoryIdentifier == silent.content.categoryIdentifier)
        #expect(audible.content.sound == .default)
        #expect(TimerNotifications.presentationOptions(for: soundOnly.content) == .sound)
        #expect(soundOnly.content.sound == .default)
        #expect(soundOnly.content.body.isEmpty)
        #expect(soundOnly.content.categoryIdentifier.isEmpty)
    }
}
