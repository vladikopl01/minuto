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
    let kind: SessionKind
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
    let previous: Int64?
    let today: Int64
    let allTime: Int64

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

        self.previous = previous
        self.today = today
        self.allTime = allTime
    }
}

struct SessionWeek {
    struct Day {
        let date: Date
        let sessions: [SessionRecord]
        let seconds: Int64
        let breakSeconds: Int64
    }

    let days: [Day]
    let previous: Date?
    let next: Date?

    var sessionCount: Int { days.reduce(0) { $0 + $1.sessions.count } }
    var seconds: Int64 { days.reduce(0) { $0 + $1.seconds } }
    var breakSeconds: Int64 { days.reduce(0) { $0 + $1.breakSeconds } }

    init?(containing date: Date, records: [SessionRecord], now: Date, calendar: Calendar) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return nil }
        var grouped: [Date: [SessionRecord]] = [:]
        var hasEarlierSessions = false
        for record in records {
            if record.endedAt < week.start {
                hasEarlierSessions = true
            } else if record.endedAt < week.end {
                let day = calendar.startOfDay(for: record.endedAt)
                grouped[day, default: []].append(record)
            }
        }

        // A local day can be 23 or 25 hours when the clocks change.
        days = (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: week.start) else { return nil }
            let day = calendar.startOfDay(for: date)
            let sessions = (grouped[day] ?? []).sorted { $0.endedAt > $1.endedAt }
            let seconds = sessions.reduce(0) { $0 + $1.focusSeconds }
            let breakSeconds = sessions.reduce(0) { $0 + ($1.kind.isBreak ? $1.elapsedSeconds : 0) }
            return Day(date: day, sessions: sessions, seconds: seconds, breakSeconds: breakSeconds)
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
