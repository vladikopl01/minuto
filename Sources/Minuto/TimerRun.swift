import Foundation

struct FocusDeadline: Equatable {
    var hours: String
    var minutes: String

    init(_ date: Date, calendar: Calendar = .current) {
        hours = String(format: "%02d", calendar.component(.hour, from: date))
        minutes = String(format: "%02d", calendar.component(.minute, from: date))
    }

    private var components: DateComponents? {
        guard hours.count <= 2, minutes.count <= 2, hours.allSatisfy(\.isNumber), minutes.allSatisfy(\.isNumber),
            let hour = Int(hours), (0..<24).contains(hour), let minute = Int(minutes), (0..<60).contains(minute)
        else { return nil }
        return DateComponents(hour: hour, minute: minute, second: 0)
    }

    var isValid: Bool { components != nil }

    // Resolve the wall time again at Start, including across midnight and clock changes.
    func next(after now: Date, calendar: Calendar = .current) -> Date? {
        guard let components else { return nil }
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
    }
}

struct ClockReading: Sendable {
    var awake: SuspendingClock.Instant = .now
    var continuous: ContinuousClock.Instant = .now
}

enum TimerDeadline: Equatable, Sendable {
    case awake(SuspendingClock.Instant)
    case continuous(ContinuousClock.Instant)

    init(after remaining: Duration, pausesDuringSleep: Bool, at now: ClockReading) {
        if pausesDuringSleep {
            self = .awake(now.awake.advanced(by: remaining))
        } else {
            self = .continuous(now.continuous.advanced(by: remaining))
        }
    }

    func remaining(at now: ClockReading = .init()) -> Duration {
        switch self {
        case .awake(let end): max(.zero, now.awake.duration(to: end))
        case .continuous(let end): max(.zero, now.continuous.duration(to: end))
        }
    }

    func sleep(untilRemaining remaining: Duration) async throws {
        let offset = .zero - remaining
        let tolerance = Duration.milliseconds(50)

        switch self {
        case .awake(let end):
            try await SuspendingClock().sleep(until: end.advanced(by: offset), tolerance: tolerance)
        case .continuous(let end):
            try await ContinuousClock().sleep(until: end.advanced(by: offset), tolerance: tolerance)
        }
    }
}

struct TimerRun: Equatable, Sendable {
    private enum State: Equatable, Sendable {
        case running(TimerDeadline)
        case paused(Duration)
    }

    let kind: SessionKind
    private(set) var duration: Duration
    private(set) var continuing: SessionRecord?
    private var state: State

    init(duration: Duration, pausesDuringSleep: Bool, at now: ClockReading, kind: SessionKind = .focus) {
        self.kind = kind
        self.duration = duration
        state = .running(TimerDeadline(after: duration, pausesDuringSleep: pausesDuringSleep, at: now))
    }

    init(extending record: SessionRecord, by extra: Duration, pausesDuringSleep: Bool, at now: ClockReading) {
        self.init(duration: extra, pausesDuringSleep: pausesDuringSleep, at: now, kind: record.kind)
        duration += .seconds(record.elapsedSeconds)
        continuing = record
    }

    // An explicit edit or deletion of the original must survive the end of the extra time.
    mutating func separateContinuation() {
        guard let continuing else { return }
        duration -= .seconds(continuing.elapsedSeconds)
        self.continuing = nil
    }

    var deadline: TimerDeadline? {
        if case .running(let deadline) = state { deadline } else { nil }
    }

    func remaining(at now: ClockReading = .init()) -> Duration {
        switch state {
        case .running(let deadline): deadline.remaining(at: now)
        case .paused(let remaining): remaining
        }
    }

    func elapsed(at now: ClockReading = .init()) -> Duration {
        duration - remaining(at: now)
    }

    func estimatedEnd(at now: ClockReading, date: Date) -> Date? {
        guard let deadline else { return nil }
        return date.addingTimeInterval(deadline.remaining(at: now) / .seconds(1))
    }

    mutating func extend(by extra: Duration) {
        guard extra > .zero else { return }
        duration += extra
        switch state {
        case .running(.awake(let end)):
            state = .running(.awake(end.advanced(by: extra)))
        case .running(.continuous(let end)):
            state = .running(.continuous(end.advanced(by: extra)))
        case .paused(let remaining):
            state = .paused(remaining + extra)
        }
    }

    mutating func pause(at now: ClockReading) {
        state = .paused(remaining(at: now))
    }

    mutating func resume(pausesDuringSleep: Bool, at now: ClockReading) {
        guard case .paused(let remaining) = state else { return }
        state = .running(TimerDeadline(after: remaining, pausesDuringSleep: pausesDuringSleep, at: now))
    }

    mutating func changeSleepPreference(pausesDuringSleep: Bool, at now: ClockReading) {
        guard deadline != nil else { return }
        pause(at: now)
        resume(pausesDuringSleep: pausesDuringSleep, at: now)
    }
}
