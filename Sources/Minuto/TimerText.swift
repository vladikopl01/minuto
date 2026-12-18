import Foundation

enum MenuBarTimeFormat: String, CaseIterable {
    case standard
    case compact
    case clock

    var title: String {
        switch self {
        case .standard: "Default"
        case .compact: "Compact"
        case .clock: "Clock"
        }
    }

    func label(for seconds: Int64) -> String {
        switch self {
        case .standard:
            TimerText.compact(seconds)
        case .compact:
            seconds >= 60 ? "\(seconds / 60)m" : "\(seconds)s"
        case .clock:
            TimerText.clock(seconds)
        }
    }

    func nextChange(remainingSeconds: Int64) -> Duration {
        // Wake when the lowest unit shown changes.
        let unit: Int64 = self == .clock || remainingSeconds < 60 ? 1 : 60
        return .seconds(remainingSeconds - remainingSeconds % unit - 1)
    }
}

enum TimerText {
    static func preset(_ minutes: Int) -> String {
        minutes.isMultiple(of: 60) ? "\(minutes / 60)h" : "\(minutes)m"
    }

    static func goalProgress(focused: Int64, goal: Int64) -> String {
        "\(min(focused, goal) * 100 / goal)%"
    }

    static func roundedUpSeconds(_ duration: Duration) -> Int64 {
        let (seconds, attoseconds) = duration.components
        return seconds + (attoseconds > 0 ? 1 : 0)
    }

    static func compact(_ seconds: Int64) -> String {
        let hours = seconds / 3_600
        let minutes = (seconds / 60) % 60

        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        if minutes > 0 {
            return "\(minutes)m"
        }
        return "\(seconds)s"
    }

    static func clock(_ seconds: Int64) -> String {
        func padded(_ value: Int64) -> String {
            (0...9).contains(value) ? "0\(value)" : String(value)
        }

        let hours = seconds / 3_600
        let minutes = (seconds / 60) % 60
        let minutesAndSeconds = "\(padded(minutes)):\(padded(seconds % 60))"
        return hours > 0 ? "\(hours):\(minutesAndSeconds)" : minutesAndSeconds
    }
}
