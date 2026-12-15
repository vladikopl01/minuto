import Foundation

struct SessionRecord: Codable, Equatable {
    let endedAt: Date
    let scheduledSeconds: Int64
    let elapsedSeconds: Int64
}

struct SessionTotals {
    let today: Int64
    let allTime: Int64

    init(records: [SessionRecord], now: Date = .now, calendar: Calendar = .current) {
        var today: Int64 = 0
        var allTime: Int64 = 0

        for record in records {
            allTime += record.elapsedSeconds
            if calendar.isDate(record.endedAt, inSameDayAs: now) {
                today += record.elapsedSeconds
            }
        }

        self.today = today
        self.allTime = allTime
    }
}

struct SessionWeek {
    struct Day {
        let date: Date
        let sessions: [SessionRecord]
        let seconds: Int64
    }

    let days: [Day]
    let previous: Date?
    let next: Date?

    var sessionCount: Int { days.reduce(0) { $0 + $1.sessions.count } }
    var seconds: Int64 { days.reduce(0) { $0 + $1.seconds } }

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
            return Day(date: day, sessions: sessions, seconds: sessions.reduce(0) { $0 + $1.elapsedSeconds })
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
