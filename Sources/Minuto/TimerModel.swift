import AppKit
import Observation
import UserNotifications

@MainActor
@Observable
final class TimerModel {
    enum PauseReason { case manual, sleep, lock }
    enum HistoryAction { case changeType, delete }

    private enum Key {
        static let duration = "lastUsedMinutes"
        static let pausesDuringSleep = "pausesDuringSleep"
        static let notifications = "notificationsEnabled"
        static let sound = "completionSound"
        static let customSound = "customSoundName"
        static let menuBarTimeFormat = "menuBarTimeFormat"
        static let appearance = "appearance"
    }

    private static let maximumMinutes = SessionSettings.validMinutes.upperBound
    private let defaults: UserDefaults
    private let store: SessionStore
    private let audio: CompletionAudio
    private let playSound: (CompletionSound) throws -> Void
    let notifications = TimerNotifications()

    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var pauseReasons: Set<PauseReason> = []
    @ObservationIgnored private var historyLoaded = false
    // Keep an unfinished edit across mode switches without writing it to Settings.
    @ObservationIgnored private var otherModeMinutes: Int?

    var durationInput: String
    private(set) var selectedKind = SessionKind.focus
    var sessions: SessionSettings {
        didSet {
            guard oldValue != sessions else { return }
            sessions.save(to: defaults)
            if oldValue.minutes(for: selectedKind) != sessions.minutes(for: selectedKind) {
                durationInput = String(sessions.minutes(for: selectedKind))
            }
            let other = selectedKind.nextSession
            if oldValue.minutes(for: other) != sessions.minutes(for: other) {
                otherModeMinutes = nil
            }
        }
    }
    private(set) var run: TimerRun?
    private(set) var menuTime: String?
    private var lastCompletion: SessionRecord?
    var didComplete: Bool { repeatableSession != nil }
    private(set) var completionCount = 0
    private(set) var records: [SessionRecord] = []
    private(set) var historyError: String?
    private var historyEdits: [(entry: SessionWeek.Entry, action: HistoryAction)] = []
    var canUndoHistoryEdit: Bool { !historyEdits.isEmpty }
    var pausesDuringSleep: Bool {
        didSet {
            guard oldValue != pausesDuringSleep else { return }
            defaults.set(pausesDuringSleep, forKey: Key.pausesDuringSleep)
            let now = ClockReading()
            run?.changeSleepPreference(pausesDuringSleep: pausesDuringSleep, at: now)
            applyPauseState(at: now)
        }
    }
    var menuBarTimeFormat: MenuBarTimeFormat {
        didSet {
            guard oldValue != menuBarTimeFormat else { return }
            defaults.set(menuBarTimeFormat.rawValue, forKey: Key.menuBarTimeFormat)
            updateCountdown()
        }
    }
    var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }
    private(set) var notificationsEnabled: Bool
    var completionSound: CompletionSound {
        didSet {
            audio.stop()
            soundMessage = nil
            defaults.set(completionSound.rawValue, forKey: Key.sound)
        }
    }
    private(set) var customSoundName: String?
    private(set) var soundMessage: String?
    var isPlayingSound: Bool { audio.isPlaying }
    private(set) var requestingNotificationPermission = false
    private(set) var notificationMessage: String?

    init(
        defaults: UserDefaults = .standard, store: SessionStore = .init(),
        playSound: ((CompletionSound) throws -> Void)? = nil
    ) {
        self.defaults = defaults
        self.store = store
        let audio = CompletionAudio(customFile: store.url.deletingLastPathComponent().appending(path: "CustomSound"))
        self.audio = audio
        self.playSound = playSound ?? audio.play

        let savedMinutes = defaults.integer(forKey: Key.duration)
        let initialMinutes = (1...Self.maximumMinutes).contains(savedMinutes) ? savedMinutes : 30
        let settings = SessionSettings.load(from: defaults, initialMinutes: initialMinutes)
        sessions = settings
        durationInput = String(settings.focusMinutes)
        pausesDuringSleep = defaults.object(forKey: Key.pausesDuringSleep) as? Bool ?? true
        let alerts = defaults.bool(forKey: Key.notifications)
        notificationsEnabled = alerts
        customSoundName = defaults.string(forKey: Key.customSound)
        // v0.0.3 coupled sound to notifications. Carry that choice over once.
        if let saved = defaults.string(forKey: Key.sound).flatMap(CompletionSound.init(rawValue:)) {
            completionSound = saved
        } else {
            let initial: CompletionSound = alerts ? .notification : .off
            completionSound = initial
            defaults.set(initial.rawValue, forKey: Key.sound)
        }
        menuBarTimeFormat =
            defaults.string(forKey: Key.menuBarTimeFormat).flatMap(MenuBarTimeFormat.init(rawValue:)) ?? .standard
        appearance = defaults.string(forKey: Key.appearance).flatMap(AppAppearance.init(rawValue:)) ?? .system
        loadHistory()
    }

    var inputMinutes: Int? { SessionSettings.minutes(from: durationInput) }

    func switchMode() {
        selectSession(selectedKind.nextSession, minutes: otherModeMinutes)
    }

    private func selectSession(_ kind: SessionKind, minutes: Int? = nil) {
        guard run == nil else { return }
        if kind != selectedKind { otherModeMinutes = inputMinutes }
        selectedKind = kind
        durationInput = String(minutes ?? sessions.minutes(for: kind))
    }

    var menuIcon: MenuBarIcon {
        if let run, run.deadline == nil { return .pause }
        if run?.kind.isBreak == true { return .rest }
        return didComplete ? .bell : .relay
    }

    var menuAccessibilityLabel: String {
        if let menuTime, let run {
            let state = run.deadline == nil ? "\(run.kind.title) paused" : run.kind.title
            return "Minuto, \(state), \(menuTime) remaining"
        }
        if didComplete, let last = records.last { return "Minuto, \(last.kind.title) complete" }
        return "Minuto"
    }

    func adjustDuration(by change: Int) {
        let minutes = inputMinutes ?? sessions.minutes(for: selectedKind)
        durationInput = String(min(Self.maximumMinutes, max(1, minutes + change)))
    }

    func start(at now: ClockReading = .init()) {
        guard run == nil, let minutes = inputMinutes else { return }
        switch selectedKind {
        case .focus: sessions.focusMinutes = minutes
        case .rest: sessions.breakMinutes = minutes
        }
        durationInput = String(minutes)
        begin(selectedKind, duration: .seconds(minutes * 60), at: now)
    }

    func restart(from notificationID: String) {
        guard let record = completedSession(for: notificationID), !record.kind.isBreak else { return }
        repeatSession(record)
    }

    var repeatableSession: SessionRecord? {
        // Editing the completed session hides Repeat. Undo can bring it back.
        guard let lastCompletion, lastCompletion == records.last else { return nil }
        return lastCompletion
    }

    func repeatLastSession() {
        guard let record = repeatableSession else { return }
        repeatSession(record)
    }

    private func repeatSession(_ record: SessionRecord) {
        guard (1...Int64(Self.maximumMinutes * 60)).contains(record.scheduledSeconds) else { return }
        selectSession(record.kind)
        begin(record.kind, duration: .seconds(record.scheduledSeconds), at: .init())
    }

    func continueCycle(from notificationID: String, category: String) {
        // A history correction can change the next mode without changing the end time.
        guard let record = completedSession(for: notificationID),
            category == TimerNotifications.category(for: record.kind).identifier
        else { return }
        selectSession(record.kind.nextSession)
        start()
    }

    private func completedSession(for notificationID: String) -> SessionRecord? {
        guard run == nil, let record = records.last, record.completed,
            record.notificationID == notificationID
        else { return nil }
        return record
    }

    private func begin(_ kind: SessionKind, duration: Duration, at now: ClockReading) {
        if notificationsEnabled, let previous = records.last { notifications.clear(previous) }
        lastCompletion = nil
        pauseReasons.remove(.manual)
        run = TimerRun(duration: duration, pausesDuringSleep: pausesDuringSleep, at: now, kind: kind)
        applyPauseState(at: now)
    }

    func toggleTimer() {
        guard let run else {
            start()
            return
        }
        if run.deadline == nil {
            resume()
        } else {
            pause()
        }
    }

    func canExtend(by minutes: Int) -> Bool {
        guard let run, minutes > 0 else { return false }
        return minutes <= Self.maximumMinutes - Int(run.duration.components.seconds / 60)
    }

    func extend(by minutes: Int, at now: ClockReading = .init()) {
        guard canExtend(by: minutes), let run else { return }
        guard run.remaining(at: now) > .zero else {
            endRun(completed: true, at: now, endedAt: .now)
            return
        }
        self.run?.extend(by: .seconds(minutes * 60))
        updateCountdown(at: now)
    }

    func pause() {
        setPaused(true, for: .manual)
    }

    func resume() {
        setPaused(false, for: .manual)
    }

    func setPaused(_ paused: Bool, for reason: PauseReason) {
        let wasPaused = shouldPause
        if paused {
            pauseReasons.insert(reason)
        } else {
            pauseReasons.remove(reason)
        }
        if wasPaused != shouldPause { applyPauseState(at: .init()) }
    }

    private var shouldPause: Bool {
        pauseReasons.contains(.manual) || (pausesDuringSleep && !pauseReasons.isEmpty)
    }

    private func applyPauseState(at now: ClockReading) {
        guard let run else { return }
        if shouldPause {
            guard run.remaining(at: now) > .zero else {
                endRun(completed: true, at: now, endedAt: .now)
                return
            }
            self.run?.pause(at: now)
        } else if run.deadline == nil {
            self.run?.resume(pausesDuringSleep: pausesDuringSleep, at: now)
        }
        updateCountdown(at: now)
    }

    func stop(at now: ClockReading = .init(), endedAt: Date = .now) {
        endRun(completed: false, at: now, endedAt: endedAt)
    }

    func quit() {
        stop()
        NSApplication.shared.terminate(nil)
    }

    func setNotificationsEnabled(_ value: Bool) async {
        guard !requestingNotificationPermission else { return }
        notificationMessage = nil
        if value {
            notificationsEnabled = await requestNotificationAccess(forSound: false)
        } else {
            notificationsEnabled = false
            if let previous = records.last { notifications.clear(previous) }
        }
        defaults.set(notificationsEnabled, forKey: Key.notifications)
    }

    private func requestNotificationAccess(forSound: Bool) async -> Bool {
        requestingNotificationPermission = true
        defer { requestingNotificationPermission = false }
        notificationMessage = nil
        do {
            let center = UNUserNotificationCenter.current()
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                notificationMessage = "Allow Minuto in macOS Notification settings."
                return false
            }
            if forSound, await center.notificationSettings().soundSetting == .disabled {
                soundMessage = "Allow notification sounds for Minuto in System Settings."
                return false
            }
            return true
        } catch {
            notificationMessage = "Couldn’t request notification permission."
            return false
        }
    }

    func selectSound(_ sound: CompletionSound) async {
        guard !requestingNotificationPermission else { return }
        if sound == .notification {
            guard await requestNotificationAccess(forSound: true) else { return }
        }
        completionSound = sound
    }

    func importSound(from source: URL) async throws {
        try await CompletionAudio.importFile(from: source, to: audio.customFile)
        customSoundName = source.lastPathComponent
        defaults.set(customSoundName, forKey: Key.customSound)
        completionSound = .custom
    }

    func previewSound() async {
        if audio.isPlaying {
            audio.stop()
            return
        }
        guard completionSound == .notification else {
            playLocalSound()
            return
        }
        guard await requestNotificationAccess(forSound: true) else { return }
        do {
            try await notifications.send(TimerNotifications.soundOnly(identifier: "sound-preview"))
            soundMessage = nil
        } catch {
            soundMessage = "Couldn’t preview the notification sound."
        }
    }

    private func playLocalSound() {
        guard completionSound != .off, completionSound != .notification else { return }
        do {
            try playSound(completionSound)
            soundMessage = nil
        } catch {
            soundMessage = "Couldn’t play the selected sound."
        }
    }

    private func updateCountdown(at now: ClockReading = .init()) {
        countdownTask?.cancel()
        countdownTask = nil
        let format = menuBarTimeFormat
        menuTime = run.map { format.label(for: TimerText.roundedUpSeconds($0.remaining(at: now))) }

        guard let deadline = run?.deadline else { return }

        countdownTask = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                let remaining = deadline.remaining()
                guard remaining > .zero else {
                    self?.endRun(completed: true, at: .init(), endedAt: .now)
                    return
                }

                let seconds = TimerText.roundedUpSeconds(remaining)
                self?.menuTime = format.label(for: seconds)

                do {
                    try await deadline.sleep(untilRemaining: format.nextChange(remainingSeconds: seconds))
                } catch {
                    return
                }
            }
        }
    }

    private func endRun(completed: Bool, at now: ClockReading, endedAt: Date) {
        guard let run else { return }

        let elapsed = completed ? run.duration : run.elapsed(at: now)
        let record = SessionRecord(
            endedAt: endedAt,
            scheduledSeconds: run.duration.components.seconds,
            elapsedSeconds: elapsed.components.seconds,
            kind: run.kind
        )
        records.append(record)

        self.run = nil
        lastCompletion = completed ? record : nil
        if completed { selectSession(run.kind.nextSession) }
        updateCountdown()
        saveHistory()

        if completed {
            completionCount += 1
            playLocalSound()
            if notificationsEnabled || completionSound == .notification {
                sendCompletionNotification(for: record)
            }
        }
    }

    func editSession(_ entry: SessionWeek.Entry, action: HistoryAction) {
        guard historyLoaded, records.indices.contains(entry.index), records[entry.index] == entry.record else { return }
        var updated = records
        switch action {
        case .changeType: updated[entry.index].kind = entry.record.kind.nextSession
        case .delete: updated.remove(at: entry.index)
        }
        guard save(updated) else { return }
        if entry.index == records.indices.last { notifications.clear(entry.record) }
        records = updated
        historyEdits.append((entry, action))
    }

    func undoHistoryEdit() {
        guard let (entry, action) = historyEdits.last else { return }
        // Restore only the edited row. New timers can finish while History is open.
        var updated = records
        switch action {
        case .changeType: updated[entry.index] = entry.record
        case .delete: updated.insert(entry.record, at: entry.index)
        }
        guard save(updated) else { return }
        records = updated
        historyEdits.removeLast()
    }

    func clearHistoryUndo() {
        historyEdits.removeAll()
    }

    private func loadHistory() {
        do {
            records = try store.load() + records
            historyLoaded = true
            historyError = nil
        } catch {
            historyError = "Couldn’t read session history."
        }
    }

    private func saveHistory() {
        if !historyLoaded { loadHistory() }
        guard historyLoaded else { return }
        _ = save(records)
    }

    private func save(_ history: [SessionRecord]) -> Bool {
        do {
            try store.save(history)
            historyError = nil
            return true
        } catch {
            historyError = "Couldn’t save session history."
            return false
        }
    }

    private func sendCompletionNotification(for record: SessionRecord) {
        Task { [weak self] in
            do {
                guard let self, self.repeatableSession == record else { return }
                if self.notificationsEnabled {
                    try await self.notifications.send(
                        TimerNotifications.request(for: record, defaultSound: self.completionSound == .notification))
                } else if self.completionSound == .notification {
                    try await self.notifications.send(TimerNotifications.soundOnly(identifier: record.notificationID))
                }
            } catch {
                self?.notificationMessage = "Couldn’t send the timer notification."
            }
        }
    }
}
