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
