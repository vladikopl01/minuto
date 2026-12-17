import UserNotifications

extension SessionRecord {
    // The same identifier can be recovered from local history after a cold launch.
    var notificationID: String { "timer.\(endedAt.timeIntervalSinceReferenceDate)" }
}

@MainActor
final class TimerNotifications: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let restartAction = "start-again"
    nonisolated static let cycleAction = "next-session"
    private weak var timer: TimerModel?
    private var center: UNUserNotificationCenter?

    private static let repeatTimer = UNNotificationAction(
        identifier: restartAction, title: "Repeat", options: [.authenticationRequired])
    static let focusCategory = UNNotificationCategory(
        identifier: "focus-complete",
        actions: [
            UNNotificationAction(identifier: cycleAction, title: "Start Break", options: [.authenticationRequired]),
            repeatTimer,
        ], intentIdentifiers: [])
    static let breakCategory = UNNotificationCategory(
        identifier: "break-complete",
        actions: [
            UNNotificationAction(identifier: cycleAction, title: "Start Focus", options: [.authenticationRequired])
        ],
        intentIdentifiers: [])

    func install(for timer: TimerModel) {
        self.timer = timer
        let center = UNUserNotificationCenter.current()
        self.center = center
        center.delegate = self
        refreshCategories()
    }

    func refreshCategories() {
        guard let timer, let center else { return }
        let minutes = timer.extraTimeEnabled ? timer.extraTimeMinutes : nil
        center.setNotificationCategories([
            Self.category(for: .focus, extraMinutes: minutes),
            Self.category(for: .rest, extraMinutes: minutes),
        ])
    }

    static func extraTimeAction(_ minutes: Int) -> String { "extra-time.\(minutes)" }

    static func category(for kind: SessionKind, extraMinutes: Int? = nil) -> UNNotificationCategory {
        let base = kind.isBreak ? breakCategory : focusCategory
        guard let minutes = extraMinutes else { return base }
        // Include the advertised minutes in the identifier so an older banner
        // can never start a different amount of time after a settings change.
        let extra = UNNotificationAction(
            identifier: extraTimeAction(minutes), title: "+\(minutes) min", options: [.authenticationRequired])
        var actions = base.actions
        actions.insert(extra, at: 1)
        return UNNotificationCategory(identifier: base.identifier, actions: actions, intentIdentifiers: [])
    }

    static func request(for record: SessionRecord, defaultSound: Bool = false) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "\(record.kind.title) complete"
        content.body = Duration.seconds(record.scheduledSeconds)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        content.categoryIdentifier = category(for: record.kind).identifier
        if defaultSound { content.sound = .default }
        return UNNotificationRequest(identifier: record.notificationID, content: content, trigger: nil)
    }

    // Let macOS play its notification tone without creating a visible banner.
    static func soundOnly(identifier: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.sound = .default
        return UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }

    func send(_ request: UNNotificationRequest) async throws {
        try await center?.add(request)
    }

    func clear(_ record: SessionRecord) {
        center?.removeDeliveredNotifications(withIdentifiers: [record.notificationID])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        Self.presentationOptions(for: notification.request.content)
    }

    nonisolated static func presentationOptions(for content: UNNotificationContent) -> UNNotificationPresentationOptions
    {
        var options: UNNotificationPresentationOptions = content.title.isEmpty ? [] : .banner
        if content.sound != nil { options.insert(.sound) }
        return options
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let request = response.notification.request
        await timer?.handleNotification(
            response.actionIdentifier, from: request.identifier, category: request.content.categoryIdentifier)
    }
}

extension TimerModel {
    func handleNotification(
        _ action: String, from notificationID: String, category: String, at now: ClockReading = .init()
    ) {
        switch action {
        case TimerNotifications.restartAction: restart(from: notificationID)
        case TimerNotifications.cycleAction: continueCycle(from: notificationID, category: category)
        case TimerNotifications.extraTimeAction(extraTimeMinutes):
            addExtraTime(from: notificationID, category: category, at: now)
        default: break
        }
    }
}
