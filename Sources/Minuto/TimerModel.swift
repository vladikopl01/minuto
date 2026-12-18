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
        static let extraTimeEnabled = "extraTimeEnabled"
        static let extraTimeMinutes = "extraTimeMinutes"
        static let separateSounds = "separateCompletionSounds"
        static let menuBarTimeFormat = "menuBarTimeFormat"
        static let appearance = "appearance"
    }

    private static let maximumMinutes = SessionSettings.validMinutes.upperBound
    static let extraTimeRange = SessionSettings.validMinutes
    private let defaults: UserDefaults
    private let store: SessionStore
    private let audio: CompletionAudio
    private let playSound: (CompletionSound, SoundSlot) throws -> Void
    let notifications = TimerNotifications()

    // Rescheduling a single wakeup avoids retaining suspended tasks on every popover dismissal.
    @ObservationIgnored private lazy var countdownTimer: DispatchSourceTimer = {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.setEventHandler { [weak self] in self?.updateCountdown(tick: true) }
        timer.activate()
        return timer
    }()
    @ObservationIgnored private var nextMenuChange = Duration.zero
    @ObservationIgnored private var stopExpiry: Task<Void, Never>?
    private var stopped: (run: TimerRun, record: SessionRecord, expires: ContinuousClock.Instant)?
    static let undoWindow = Duration.seconds(8)
    var undoableStop: (kind: SessionKind, deadline: ContinuousClock.Instant)? {
        stopped.map { ($0.run.kind, $0.expires) }
    }
    var canUndoStop: Bool { stopped != nil }
    @ObservationIgnored private var lastCelebratedDay: Date?
    private(set) var celebratingGoal = false
    @ObservationIgnored private var pauseReasons: Set<PauseReason> = []
    // A cold launch can display the idle menu bar icon without decoding any history.
    @ObservationIgnored private lazy var history = SessionHistory(store: store)
    // Keep an unfinished edit across mode switches without writing it to Settings.
    @ObservationIgnored private var otherModeMinutes: Int?

    var durationInput: String
    var focusUntil: FocusDeadline?
    private(set) var selectedKind = SessionKind.focus
    var sessions: SessionSettings {
        didSet {
            guard oldValue != sessions else { return }
            sessions.save(to: defaults)
            if oldValue.dailyGoal != sessions.dailyGoal { celebratingGoal = false }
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
    // Only the live readouts observe this sample.
    private(set) var popoverTime = ClockReading()
    var isPopoverVisible = false {
        didSet {
            if oldValue != isPopoverVisible, run?.deadline != nil { updateCountdown() }
        }
    }
    private var lastCompletion: SessionRecord?
    var didComplete: Bool { repeatableSession != nil }
    private(set) var completionCount = 0
    var records: [SessionRecord] { history.records }
    var historyError: String? { history.error }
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
    var extraTimeEnabled: Bool {
        didSet {
            guard oldValue != extraTimeEnabled else { return }
            defaults.set(extraTimeEnabled, forKey: Key.extraTimeEnabled)
            notifications.refreshCategories()
        }
    }
    var extraTimeMinutes: Int {
        didSet {
            guard Self.extraTimeRange.contains(extraTimeMinutes) else {
                extraTimeMinutes = oldValue
                return
            }
            guard oldValue != extraTimeMinutes else { return }
            defaults.set(extraTimeMinutes, forKey: Key.extraTimeMinutes)
            notifications.refreshCategories()
        }
    }
    private var soundChoices: [SoundSlot: CompletionSound]
    private(set) var customSoundNames: [SoundSlot: String]
    var separateSounds: Bool {
        didSet {
            guard oldValue != separateSounds else { return }
            audio.stop()
            soundMessage = nil
            if separateSounds { seedSeparateSounds() }
            defaults.set(separateSounds, forKey: Key.separateSounds)
        }
    }
    private(set) var soundMessage: String?
    var playingSound: SoundSlot? { audio.playingSlot }
    private(set) var requestingNotificationPermission = false
    private(set) var notificationMessage: String?

    init(
        defaults: UserDefaults = .standard, store: SessionStore = .init(),
        playSound: ((CompletionSound, SoundSlot) throws -> Void)? = nil
    ) {
        self.defaults = defaults
        self.store = store
        let audio = CompletionAudio(directory: store.url.deletingLastPathComponent())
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
        extraTimeEnabled = defaults.object(forKey: Key.extraTimeEnabled) as? Bool ?? true
        let extraMinutes = defaults.integer(forKey: Key.extraTimeMinutes)
        extraTimeMinutes = Self.extraTimeRange.contains(extraMinutes) ? extraMinutes : 5
        separateSounds = defaults.bool(forKey: Key.separateSounds)
        var choices: [SoundSlot: CompletionSound] = [:]
        var names: [SoundSlot: String] = [:]
        for slot in SoundSlot.allCases {
            choices[slot] = defaults.string(forKey: slot.soundKey).flatMap(CompletionSound.init(rawValue:))
            names[slot] = defaults.string(forKey: slot.customNameKey)
        }
        // v0.0.3 coupled sound to notifications. Carry that choice over once.
        if choices[.shared] == nil {
            let initial: CompletionSound = alerts ? .notification : .off
            choices[.shared] = initial
            defaults.set(initial.rawValue, forKey: SoundSlot.shared.soundKey)
        }
        soundChoices = choices
        customSoundNames = names
        menuBarTimeFormat =
            defaults.string(forKey: Key.menuBarTimeFormat).flatMap(MenuBarTimeFormat.init(rawValue:)) ?? .standard
        appearance = defaults.string(forKey: Key.appearance).flatMap(AppAppearance.init(rawValue:)) ?? .system
    }

    var inputMinutes: Int? { SessionSettings.minutes(from: durationInput) }

    func switchMode() {
        selectSession(selectedKind.nextSession, minutes: otherModeMinutes)
    }

    private func selectSession(_ kind: SessionKind, minutes: Int? = nil) {
        guard run == nil else { return }
        focusUntil = nil
        if kind != selectedKind { otherModeMinutes = inputMinutes }
        selectedKind = kind
        durationInput = String(minutes ?? sessions.minutes(for: kind))
    }

    var menuIcon: MenuBarIcon {
        if let run, run.deadline == nil { return .pause }
        if run?.kind.isBreak == true { return .rest }
        if celebratingGoal { return .goal }
        return didComplete ? .bell : .relay
    }

    var menuAccessibilityLabel: String {
        if let menuTime, let run {
            let state = run.deadline == nil ? "\(run.kind.title) paused" : run.kind.title
            return "Minuto, \(state), \(menuTime) remaining"
        }
        if celebratingGoal { return "Minuto, daily focus goal reached" }
        if didComplete, let last = records.last { return "Minuto, \(last.kind.title) complete" }
        return "Minuto"
    }

    func adjustDuration(by change: Int, date: Date = .now) {
        if let focusUntil, selectedKind == .focus {
            let end = focusUntil.next(after: date) ?? date
            self.focusUntil = FocusDeadline(end.addingTimeInterval(TimeInterval(change) * 60))
            return
        }
        let minutes = inputMinutes ?? sessions.minutes(for: selectedKind)
        durationInput = String(min(Self.maximumMinutes, max(1, minutes + change)))
    }

    func start(at now: ClockReading = .init(), date: Date = .now) {
        guard run == nil else { return }
        if selectedKind == .focus, let focusUntil {
            guard let end = focusUntil.next(after: date), end > date else { return }
            begin(.focus, duration: .seconds(end.timeIntervalSince(date)), at: now)
            return
        }
        guard let minutes = inputMinutes else { return }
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

    func addExtraTime(from notificationID: String, category: String, at now: ClockReading = .init()) {
        guard extraTimeEnabled, let record = completedSession(for: notificationID),
            category == TimerNotifications.category(for: record.kind).identifier,
            record.scheduledSeconds > 0,
            record.scheduledSeconds <= Int64((Self.maximumMinutes - extraTimeMinutes) * 60)
        else { return }
        // Keep the completed portion in history and on disk until the continuation ends.
        selectSession(record.kind)
        let extended = TimerRun(
            extending: record, by: .seconds(extraTimeMinutes * 60), pausesDuringSleep: pausesDuringSleep, at: now)
        begin(extended, at: now)
    }

    private func completedSession(for notificationID: String) -> SessionRecord? {
        guard run == nil, let record = records.last, record.completed,
            record.notificationID == notificationID
        else { return nil }
        return record
    }

    private func begin(_ kind: SessionKind, duration: Duration, at now: ClockReading) {
        begin(TimerRun(duration: duration, pausesDuringSleep: pausesDuringSleep, at: now, kind: kind), at: now)
    }

    private func begin(_ session: TimerRun, at now: ClockReading) {
        if notificationsEnabled, let previous = records.last { notifications.clear(previous) }
        clearStop()
        celebratingGoal = false
        focusUntil = nil
        lastCompletion = nil
        pauseReasons.remove(.manual)
        run = session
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
        guard let run, SessionSettings.validMinutes.contains(minutes) else { return false }
        return run.duration <= .seconds((Self.maximumMinutes - minutes) * 60)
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
        if wasPaused != shouldPause {
            applyPauseState(at: .init())
        } else if reason == .sleep, !paused, !pausesDuringSleep, run?.deadline != nil {
            // Dispatch time excludes sleep. Catch up with the continuous deadline on wake.
            updateCountdown()
        }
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

    private func offerUndo(for run: TimerRun, record: SessionRecord, at now: ClockReading) {
        var frozen = run
        frozen.pause(at: now)
        let expires = now.continuous.advanced(by: Self.undoWindow)
        stopped = (frozen, record, expires)
        stopExpiry = Task { [weak self] in
            do {
                try await ContinuousClock().sleep(until: expires)
                self?.clearStop()
            } catch {}
        }
    }

    private func clearStop() {
        stopExpiry?.cancel()
        stopExpiry = nil
        stopped = nil
    }

    func undoStop(at now: ClockReading = .init()) {
        guard let stopped, stopped.expires > now.continuous, run == nil, records.last == stopped.record else {
            clearStop()
            return
        }
        var restored = Array(records.dropLast())
        if let previous = stopped.run.continuing { restored.append(previous) }
        guard history.replace(with: restored) else { return }
        clearStop()
        celebratingGoal = false
        selectSession(stopped.run.kind)
        run = stopped.run
        applyPauseState(at: now)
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

    func sound(for slot: SoundSlot) -> CompletionSound {
        soundChoices[slot] ?? .off
    }

    private func seedSeparateSounds() {
        let shared = sound(for: .shared)
        for slot in [SoundSlot.focus, .rest] where soundChoices[slot] == nil {
            do {
                if shared == .custom {
                    try audio.copySharedFile(to: slot)
                    saveCustomName(customSoundNames[.shared] ?? shared.rawValue, for: slot)
                }
                saveSound(shared, for: slot)
            } catch {
                saveSound(.off, for: slot)
                soundMessage = "Couldn’t copy the shared sound. Choose a new sound."
            }
        }
    }

    private func saveSound(_ sound: CompletionSound, for slot: SoundSlot) {
        if audio.playingSlot == slot { audio.stop() }
        soundChoices[slot] = sound
        defaults.set(sound.rawValue, forKey: slot.soundKey)
    }

    func selectSound(_ sound: CompletionSound, for slot: SoundSlot) async {
        guard !requestingNotificationPermission else { return }
        if sound == .notification {
            guard await requestNotificationAccess(forSound: true) else { return }
        }
        soundMessage = nil
        saveSound(sound, for: slot)
    }

    private func saveCustomName(_ name: String, for slot: SoundSlot) {
        customSoundNames[slot] = name
        defaults.set(name, forKey: slot.customNameKey)
    }

    func importSound(from source: URL, for slot: SoundSlot) async throws {
        try await CompletionAudio.importFile(from: source, to: audio.customFile(for: slot))
        soundMessage = nil
        saveCustomName(source.lastPathComponent, for: slot)
        saveSound(.custom, for: slot)
    }

    func previewSound(for slot: SoundSlot) async {
        if audio.playingSlot == slot {
            audio.stop()
            return
        }
        let choice = sound(for: slot)
        playLocalSound(choice, for: slot)
        guard choice == .notification else { return }
        guard await requestNotificationAccess(forSound: true) else { return }
        do {
            try await notifications.send(TimerNotifications.soundOnly(identifier: "sound-preview"))
            soundMessage = nil
        } catch {
            soundMessage = "Couldn’t preview the notification sound."
        }
    }

    private func playLocalSound(_ choice: CompletionSound, for slot: SoundSlot) {
        guard choice != .off else { return }
        if choice == .notification {
            audio.stop()
            return
        }
        do {
            try playSound(choice, slot)
            soundMessage = nil
        } catch {
            soundMessage = "Couldn’t play the selected sound."
        }
    }

    private func updateCountdown(at now: ClockReading = .init(), tick: Bool = false) {
        guard let run else {
            menuTime = nil
            countdownTimer.schedule(deadline: .distantFuture)
            return
        }

        let remaining = run.remaining(at: now)
        guard remaining > .zero else {
            endRun(completed: true, at: now, endedAt: .now)
            return
        }

        let seconds = TimerText.roundedUpSeconds(remaining)
        if !tick || isPopoverVisible { popoverTime = now }
        if !tick || remaining <= nextMenuChange {
            menuTime = menuBarTimeFormat.label(for: seconds)
            nextMenuChange = menuBarTimeFormat.nextChange(remainingSeconds: seconds)
        }
        guard let deadline = run.deadline else {
            countdownTimer.schedule(deadline: .distantFuture)
            return
        }

        // Dispatch only wakes the UI. Measure against the run's clock so late ticks never accumulate.
        let next = isPopoverVisible ? Duration.seconds(seconds - 1) : nextMenuChange
        let delay = max(.zero, deadline.remaining() - next)
        countdownTimer.schedule(deadline: .now() + delay / .seconds(1), leeway: .milliseconds(50))
    }

    private func endRun(completed: Bool, at now: ClockReading, endedAt: Date) {
        guard let run else { return }

        let completed = completed || run.remaining(at: now) == .zero
        let scheduled = TimerText.roundedUpSeconds(run.duration)
        let record = SessionRecord(
            endedAt: endedAt,
            scheduledSeconds: scheduled,
            elapsedSeconds: completed ? scheduled : run.elapsed(at: now).components.seconds,
            kind: run.kind
        )
        self.run = nil
        lastCompletion = completed ? record : nil
        if completed { selectSession(run.kind.nextSession) }
        updateCountdown()
        history.finish(record, replacing: run.continuing)
        if !completed, history.isLoaded { offerUndo(for: run, record: record, at: now) }
        celebrateGoalIfReached(by: record, replacing: run.continuing)

        if completed {
            completionCount += 1
            let slot = SoundSlot.forSession(record.kind, separate: separateSounds)
            let choice = sound(for: slot)
            playLocalSound(choice, for: slot)
            if notificationsEnabled || choice == .notification {
                sendCompletionNotification(for: record, defaultSound: choice == .notification)
            }
        }
    }

    private func celebrateGoalIfReached(by record: SessionRecord, replacing original: SessionRecord?) {
        guard record.kind == .focus, sessions.dailyGoal != nil else { return }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: record.endedAt)
        guard lastCelebratedDay != day else { return }
        let total = SessionTotals(records: records, now: record.endedAt, calendar: calendar).today
        var before = total - record.elapsedSeconds
        if let original, calendar.isDate(original.endedAt, inSameDayAs: day) { before += original.elapsedSeconds }
        celebrateGoalIfReached(from: before, to: total, date: record.endedAt)
    }

    func celebrateGoalIfReached(from before: Int64, to total: Int64, date: Date) {
        guard let goal = sessions.dailyGoal, before < goal, total >= goal else { return }
        let day = Calendar.current.startOfDay(for: date)
        guard lastCelebratedDay != day else { return }
        lastCelebratedDay = day
        celebratingGoal = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.lastCelebratedDay == day { self?.celebratingGoal = false }
        }
    }

    func editSession(_ entry: SessionWeek.Entry, action: HistoryAction) {
        guard records.indices.contains(entry.index), records[entry.index] == entry.record else { return }
        let isLast = entry.index == records.indices.last
        var updated = records
        switch action {
        case .changeType: updated[entry.index].kind = entry.record.kind.nextSession
        case .delete: updated.remove(at: entry.index)
        }
        guard history.replace(with: updated) else { return }
        celebratingGoal = false
        if isLast {
            notifications.clear(entry.record)
            run?.separateContinuation()
            clearStop()
        }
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
        guard history.replace(with: updated) else { return }
        historyEdits.removeLast()
    }

    func clearHistoryUndo() {
        historyEdits.removeAll()
    }

    private func sendCompletionNotification(for record: SessionRecord, defaultSound: Bool) {
        Task { [weak self] in
            do {
                guard let self, self.repeatableSession == record else { return }
                if self.notificationsEnabled {
                    try await self.notifications.send(
                        TimerNotifications.request(for: record, defaultSound: defaultSound))
                } else if defaultSound {
                    try await self.notifications.send(TimerNotifications.soundOnly(identifier: record.notificationID))
                }
            } catch {
                self?.notificationMessage = "Couldn’t send the timer notification."
            }
        }
    }
}
