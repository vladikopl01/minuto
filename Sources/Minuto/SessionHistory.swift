import Foundation
import Observation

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
        let day = calendar.dateInterval(of: .day, for: now)

        for record in records where record.kind == kind {
            previous = record.elapsedSeconds
            allTime += record.elapsedSeconds
            if let day, record.endedAt >= day.start, record.endedAt < day.end {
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

@MainActor
@Observable
final class SessionHistory {
    private let store: SessionStore
    @ObservationIgnored private var revision: SessionStore.Revision?
    private(set) var isLoaded = false
    private(set) var records: [SessionRecord] = []
    private(set) var error: String?

    init(store: SessionStore) {
        self.store = store
        load()
    }

    private func load() {
        do {
            let base = store.revision
            let saved = try store.load()
            // A retry can have unsaved sessions waiting in memory.
            revision = records.isEmpty ? base : nil
            records = records.isEmpty ? saved : saved + records
            isLoaded = true
            error = nil
        } catch {
            self.error = "Couldn’t read session history."
        }
    }

    func finish(_ record: SessionRecord, replacing original: SessionRecord?) {
        if let original, records.last == original { records.removeLast() }
        records.append(record)
        if !isLoaded { load() }
        guard isLoaded else { return }
        _ = save(records, appending: original == nil)
    }

    // Keep a finished session in memory on failure, but only apply edits that reached disk.
    func replace(with updated: [SessionRecord]) -> Bool {
        guard isLoaded, save(updated, appending: false) else { return false }
        records = updated
        return true
    }

    private func save(_ history: [SessionRecord], appending: Bool) -> Bool {
        do {
            try store.save(history, appendingTo: appending ? revision : nil)
            revision = store.revision
            error = nil
            return true
        } catch {
            revision = nil
            self.error = "Couldn’t save session history."
            return false
        }
    }
}

struct SessionStore {
    private static let batchSize = 256
    let url: URL

    init(url: URL = .applicationSupportDirectory.appending(path: "Minuto/Sessions.json")) {
        self.url = url
    }

    func load() throws -> [SessionRecord] {
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return try JSONDecoder().decode([SessionRecord].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    struct Revision: Equatable {
        let file: Data
        let generation: Data
    }

    var revision: Revision? {
        var file = url
        file.removeAllCachedResourceValues()
        guard
            let values = try? file.resourceValues(forKeys: [
                .isRegularFileKey, .fileResourceIdentifierKey, .generationIdentifierKey,
            ]), values.isRegularFile == true,
            let identifier = values.fileResourceIdentifier as? Data,
            let generation = values.generationIdentifier as? Data
        else { return nil }
        return Revision(file: identifier, generation: generation)
    }

    func save(_ records: [SessionRecord], appendingTo base: Revision? = nil) throws {
        // For short histories, encoding the entire file costs less than cloning it.
        if records.count > Self.batchSize, let base, let last = records.last, try append(last, to: base) { return }
        let data = try encode(records)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    // Bound JSONEncoder's temporary allocations during edits. Join the contents
    // of each encoded array so Sessions.json remains a single flat array.
    private func encode(_ records: [SessionRecord]) throws -> Data {
        let encoder = JSONEncoder()
        guard records.count > Self.batchSize else { return try encoder.encode(records) }

        var data = Data("[".utf8)
        for start in stride(from: 0, to: records.count, by: Self.batchSize) {
            let batch = records[start...].prefix(Self.batchSize)
            let encoded = try encoder.encode(Array(batch))
            if start > 0 { data.append(UInt8(ascii: ",")) }
            data.append(encoded.dropFirst().dropLast())
        }
        data.append(UInt8(ascii: "]"))
        return data
    }

    // On APFS, change only the tail of a copy-on-write clone. The live JSON array
    // stays intact until the atomic replacement succeeds, even if Minuto quits.
    private func append(_ record: SessionRecord, to base: Revision) throws -> Bool {
        let copy = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString)")
        guard revision == base, clonefile(url.path, copy.path, UInt32(CLONE_NOFOLLOW)) == 0 else { return false }
        defer { try? FileManager.default.removeItem(at: copy) }

        let file = try FileHandle(forUpdating: copy)
        let length = try file.seekToEnd()
        // A nonempty array written by Minuto ends in "}]" with no trailing whitespace.
        guard length > 2 else { return false }
        try file.seek(toOffset: length - 2)
        guard try file.read(upToCount: 2) == Data("}]".utf8) else { return false }
        try file.seek(toOffset: length - 1)
        var suffix = Data(",".utf8)
        suffix.append(try JSONEncoder().encode(record))
        suffix.append(UInt8(ascii: "]"))
        try file.write(contentsOf: suffix)
        try file.close()
        _ = try FileManager.default.replaceItemAt(url, withItemAt: copy)
        return true
    }
}
