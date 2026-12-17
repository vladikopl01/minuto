import Foundation

enum SessionKind: String, Codable, Sendable {
    case focus, rest

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        // Local builds 7–9 could also write ordinary timers and long breaks to Sessions.json.
        switch value {
        case "focus", "timer": self = .focus
        case "rest", "longBreak": self = .rest
        default:
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown session kind: \(value)")
        }
    }

    var isBreak: Bool { self == .rest }
    var nextSession: Self { isBreak ? .focus : .rest }
    var title: String { isBreak ? "Break" : "Focus" }
}

struct SessionRecord: Codable, Equatable {
    let endedAt: Date
    let scheduledSeconds: Int64
    let elapsedSeconds: Int64
    var kind: SessionKind
    // Preserve text already saved by build 7 when rewriting Sessions.json.
    private let label: String?

    var completed: Bool { elapsedSeconds == scheduledSeconds }
    var focusSeconds: Int64 { kind.isBreak ? 0 : elapsedSeconds }

    init(endedAt: Date, scheduledSeconds: Int64, elapsedSeconds: Int64, kind: SessionKind = .focus) {
        self.endedAt = endedAt
        self.scheduledSeconds = scheduledSeconds
        self.elapsedSeconds = elapsedSeconds
        self.kind = kind
        label = nil
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        endedAt = try values.decode(Date.self, forKey: .endedAt)
        scheduledSeconds = try values.decode(Int64.self, forKey: .scheduledSeconds)
        elapsedSeconds = try values.decode(Int64.self, forKey: .elapsedSeconds)
        // v0.0.1 and v0.0.2 saved ordinary timers without a kind.
        kind = try values.decodeIfPresent(SessionKind.self, forKey: .kind) ?? .focus
        label = try values.decodeIfPresent(String.self, forKey: .label)
    }
}

struct SessionTotals {
    let kind: SessionKind
    let previous: Int64?
    private(set) var today: Int64
    private(set) var allTime: Int64

    init(records: [SessionRecord], kind: SessionKind = .focus, now: Date = .now, calendar: Calendar = .current) {
        var previous: Int64?
        var today: Int64 = 0
        var allTime: Int64 = 0

        for record in records where record.kind == kind {
            previous = record.elapsedSeconds
            allTime += record.elapsedSeconds
            if calendar.isDate(record.endedAt, inSameDayAs: now) {
                today += record.elapsedSeconds
            }
        }

        self.kind = kind
        self.previous = previous
        self.today = today
        self.allTime = allTime
    }

    // Keep saved history immutable while the visible countdown advances. A continuation
    // already includes the original session in its elapsed time and in saved history.
    func including(_ run: TimerRun?, at now: ClockReading, date: Date, calendar: Calendar = .current) -> Self {
        guard let run, run.kind == kind else { return self }
        var result = self
        let elapsed = max(0, run.elapsed(at: now).components.seconds)
        result.today += elapsed
        result.allTime += elapsed
        if let original = run.continuing {
            result.allTime -= original.elapsedSeconds
            if calendar.isDate(original.endedAt, inSameDayAs: date) { result.today -= original.elapsedSeconds }
        }
        return result
    }
}

struct SessionWeek {
    // Keep the original position when sorting a day. Two timers can share an end time.
    struct Entry {
        let index: Int
        let record: SessionRecord
    }

    struct Day {
        let date: Date
        let isToday: Bool
        let sessions: [Entry]
        let seconds: Int64
        let breakSeconds: Int64
    }

    let days: [Day]
    let previous: Date?
    let next: Date?

    var sessionCount: Int { days.reduce(0) { $0 + $1.sessions.count } }
    var seconds: Int64 { days.reduce(0) { $0 + $1.seconds } }
    var breakSeconds: Int64 { days.reduce(0) { $0 + $1.breakSeconds } }

    func selectedDay(on date: Date?, calendar: Calendar) -> Day? {
        // Browsing by week opens the latest session. A deliberate selection can be empty.
        guard let date else { return days.last { !$0.sessions.isEmpty } }
        return days.first { calendar.isDate($0.date, inSameDayAs: date) }
    }

    init?(containing date: Date, records: [SessionRecord], now: Date, calendar: Calendar) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return nil }
        var grouped: [Date: [Entry]] = [:]
        var hasEarlierSessions = false
        for (index, record) in records.enumerated() {
            if record.endedAt < week.start {
                hasEarlierSessions = true
            } else if record.endedAt < week.end {
                let day = calendar.startOfDay(for: record.endedAt)
                grouped[day, default: []].append(Entry(index: index, record: record))
            }
        }

        let today = calendar.startOfDay(for: now)
        // A local day can be 23 or 25 hours when the clocks change.
        days = (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: week.start) else { return nil }
            let day = calendar.startOfDay(for: date)
            let sessions = (grouped[day] ?? []).sorted { $0.record.endedAt > $1.record.endedAt }
            let seconds = sessions.reduce(0) { $0 + $1.record.focusSeconds }
            let breakSeconds = sessions.reduce(0) { $0 + ($1.record.kind.isBreak ? $1.record.elapsedSeconds : 0) }
            return Day(
                date: day, isToday: day == today, sessions: sessions, seconds: seconds, breakSeconds: breakSeconds)
        }
        previous = hasEarlierSessions ? calendar.date(byAdding: .weekOfYear, value: -1, to: week.start) : nil
        next = week.end <= now ? week.end : nil
    }
}

struct SessionStore {
    let url: URL

    init(url: URL = .applicationSupportDirectory.appending(path: "Minuto/Sessions.json")) {
        self.url = url
    }

    func load() throws -> [SessionRecord] {
        do {
            return try JSONDecoder().decode([SessionRecord].self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    func save(_ records: [SessionRecord]) throws {
        let data = try JSONEncoder().encode(records)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
