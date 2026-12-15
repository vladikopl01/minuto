import UserNotifications

extension SessionRecord {
    // The same identifier can be recovered from local history after a cold launch.
    var notificationID: String { "timer.\(endedAt.timeIntervalSinceReferenceDate)" }
}

@MainActor
final class TimerNotifications: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let restartAction = "start-again"
    private weak var timer: TimerModel?
    private var center: UNUserNotificationCenter?

    static let category: UNNotificationCategory = {
        let restart = UNNotificationAction(
            identifier: restartAction, title: "Repeat", options: [.authenticationRequired])
        return UNNotificationCategory(identifier: "timer-complete", actions: [restart], intentIdentifiers: [])
    }()

    func install(for timer: TimerModel) {
        self.timer = timer
        let center = UNUserNotificationCenter.current()
        self.center = center
        center.delegate = self
        center.setNotificationCategories([Self.category])
    }

    static func request(for record: SessionRecord) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Timer complete"
        content.body = Duration.seconds(record.scheduledSeconds)
            .formatted(.units(allowed: [.hours, .minutes], width: .wide))
        content.categoryIdentifier = category.identifier
        content.sound = .default
        return UNNotificationRequest(identifier: record.notificationID, content: content, trigger: nil)
    }

    func send(for record: SessionRecord) async throws {
        try await center?.add(Self.request(for: record))
    }

    func clear(_ record: SessionRecord) {
        center?.removeDeliveredNotifications(withIdentifiers: [record.notificationID])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == Self.restartAction else { return }
        let identifier = response.notification.request.identifier
        await timer?.restart(from: identifier)
    }
}
