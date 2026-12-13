import AppKit

extension TimerModel {
    // macOS posts lock changes separately from sleep, even when the Mac stays awake.
    private static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    func observeSystemEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let handler = #selector(handleSystemEvent(_:))

        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(self, selector: handler, name: name, object: nil)
        }
        for name in [Self.screenLocked, Self.screenUnlocked] {
            distributed.addObserver(self, selector: handler, name: name, object: nil,
                                    suspensionBehavior: .deliverImmediately)
        }
    }

    @objc func handleSystemEvent(_ event: Notification) {
        switch event.name {
        case NSWorkspace.willSleepNotification: setPaused(true, for: .sleep)
        case NSWorkspace.didWakeNotification: setPaused(false, for: .sleep)
        case Self.screenLocked: setPaused(true, for: .lock)
        case Self.screenUnlocked: setPaused(false, for: .lock)
        default: break
        }
    }
}
