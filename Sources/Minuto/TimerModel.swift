import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class TimerModel {
    enum PauseReason { case manual, sleep, lock }

    private enum Key {
        static let duration = "lastUsedMinutes"
        static let pausesDuringSleep = "pausesDuringSleep"
        static let notifications = "notificationsEnabled"
        static let menuBarTimeFormat = "menuBarTimeFormat"
        static let appearance = "appearance"
    }

    private static let maximumMinutes = Int(Int32.max) / 60
    private let defaults: UserDefaults
    private let store: SessionStore
    private let notificationDelegate = TimerNotificationDelegate()

    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var pauseReasons: Set<PauseReason> = []
    @ObservationIgnored private var historyLoaded = false
    @ObservationIgnored private var lastUsedMinutes: Int

    var durationInput: String
    private(set) var run: TimerRun?
    private(set) var menuTime: String?
    private(set) var didComplete = false
    private(set) var completionCount = 0
    private(set) var records: [SessionRecord] = []
    private(set) var historyError: String?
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
    private(set) var requestingNotificationPermission = false
    private(set) var notificationMessage: String?

    init(defaults: UserDefaults = .standard, store: SessionStore = .init()) {
        self.defaults = defaults
        self.store = store

        let savedMinutes = defaults.integer(forKey: Key.duration)
        let initialMinutes = (1...Self.maximumMinutes).contains(savedMinutes) ? savedMinutes : 30
        lastUsedMinutes = initialMinutes
        durationInput = String(initialMinutes)
        pausesDuringSleep = defaults.object(forKey: Key.pausesDuringSleep) as? Bool ?? true
        notificationsEnabled = defaults.bool(forKey: Key.notifications)
        menuBarTimeFormat =
            defaults.string(forKey: Key.menuBarTimeFormat).flatMap(MenuBarTimeFormat.init(rawValue:)) ?? .standard
        appearance = defaults.string(forKey: Key.appearance).flatMap(AppAppearance.init(rawValue:)) ?? .system
        loadHistory()
    }

    var inputMinutes: Int? {
        guard let minutes = Int(durationInput.trimmingCharacters(in: .whitespacesAndNewlines)),
            (1...Self.maximumMinutes).contains(minutes)
        else { return nil }
        return minutes
    }

    var menuIcon: MenuBarIcon {
        if let run, run.deadline == nil { return .pause }
        return didComplete ? .bell : .relay
    }

    var menuAccessibilityLabel: String {
        if let menuTime {
            return run?.deadline == nil ? "Minuto, paused with \(menuTime) remaining" : "Minuto, \(menuTime) remaining"
        }
        return didComplete ? "Minuto, timer complete" : "Minuto"
    }

    func adjustDuration(by change: Int) {
        let minutes = inputMinutes ?? lastUsedMinutes
        durationInput = String(min(Self.maximumMinutes, max(1, minutes + change)))
    }

    func start(at now: ClockReading = .init()) {
        guard run == nil, let minutes = inputMinutes else { return }
        defaults.set(minutes, forKey: Key.duration)
        lastUsedMinutes = minutes
        durationInput = String(minutes)
        didComplete = false
        pauseReasons.remove(.manual)
        run = TimerRun(duration: .seconds(minutes * 60), pausesDuringSleep: pausesDuringSleep, at: now)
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
        updateCountdown()
    }

    func stop(at now: ClockReading = .init(), endedAt: Date = .now) {
        endRun(completed: false, at: now, endedAt: endedAt)
    }

    func quit() {
        stop()
        exit(EXIT_SUCCESS)
    }

    func setNotificationsEnabled(_ value: Bool) async {
        guard !requestingNotificationPermission else { return }
        notificationMessage = nil

        if value {
            requestingNotificationPermission = true
            defer { requestingNotificationPermission = false }

            do {
                notificationsEnabled = try await UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert, .sound])
                if !notificationsEnabled {
                    notificationMessage = "Allow Minuto in macOS Notification settings."
                }
            } catch {
                notificationMessage = "Couldn’t request notification permission."
            }
        } else {
            notificationsEnabled = false
        }

        defaults.set(notificationsEnabled, forKey: Key.notifications)
    }

    private func updateCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        let format = menuBarTimeFormat
        menuTime = run.map { format.label(for: TimerText.roundedUpSeconds($0.remaining())) }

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
        records.append(
            SessionRecord(
                endedAt: endedAt,
                scheduledSeconds: run.duration.components.seconds,
                elapsedSeconds: elapsed.components.seconds
            ))

        self.run = nil
        didComplete = completed
        updateCountdown()
        saveHistory()

        if completed {
            completionCount += 1
            sendCompletionNotification()
        }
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

        do {
            try store.save(records)
            historyError = nil
        } catch {
            historyError = "Couldn’t save session history."
        }
    }

    private func sendCompletionNotification() {
        guard notificationsEnabled else { return }

        let center = UNUserNotificationCenter.current()
        center.delegate = notificationDelegate

        let content = UNMutableNotificationContent()
        content.title = "Timer complete"
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)

        Task { [weak self] in
            do {
                try await center.add(request)
            } catch {
                self?.notificationMessage = "Couldn’t send the timer notification."
            }
        }
    }
}

private final class TimerNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
