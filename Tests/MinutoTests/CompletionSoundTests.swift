import AppKit
import Testing
import UserNotifications
@testable import Minuto

@MainActor
struct CompletionSoundTests {
    private let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Resources")

    @Test func macAndMinutoSoundsDecodeWithoutPlayingAudio() throws {
        let player = CompletionAudio(customFile: resources.appending(path: "unused"), resources: resources)
        #expect(CompletionSound.macAlerts.count == 14)
        for choice in CompletionSound.originals + CompletionSound.macAlerts {
            let sound = try #require(player.load(choice), "Could not load \(choice.rawValue)")
            #expect(sound.duration > 0)
        }
    }

    @Test func customFileSurvivesMovingTheOriginalAndAnInvalidReplacement() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let suite = "MinutoTests.\(folder.lastPathComponent)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }

        let source = folder.appending(path: "Morning bell.wav")
        try FileManager.default.copyItem(at: resources.appending(path: "Sounds/Relay.wav"), to: source)
        let store = SessionStore(url: folder.appending(path: "Sessions.json"))
        var previews: [CompletionSound] = []
        let timer = TimerModel(defaults: defaults, store: store, playSound: { previews.append($0) })
        try await timer.importSound(from: source)
        #expect(timer.completionSound == .custom)
        #expect(previews.isEmpty)
        try FileManager.default.removeItem(at: source)
        await timer.previewSound()
        #expect(previews == [.custom])
        let player = CompletionAudio(customFile: folder.appending(path: "CustomSound"))
        let duration = try #require(player.load(.custom)?.duration)
        #expect(duration > 0)

        let invalid = folder.appending(path: "Broken.wav")
        try Data("invalid audio".utf8).write(to: invalid)
        await #expect(throws: CocoaError.self) {
            try await timer.importSound(from: invalid)
        }
        let reopened = TimerModel(defaults: defaults, store: store)
        #expect(reopened.customSoundName == source.lastPathComponent)
        #expect(reopened.completionSound == .custom)
        #expect(player.load(.custom)?.duration == duration)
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
