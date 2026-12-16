import Foundation

struct SessionSettings: Codable, Equatable {
    static let validMinutes = 1...(Int(Int32.max) / 60)
    static let presetLimit = 3

    var focusMinutes = 30
    var breakMinutes = 15
    var goalEnabled = false
    var goalMinutes = 120
    private var presets = [15, 30, 60]  // Focus keeps the former shared list.
    private var breakPresets = [5, 15, 30]

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        focusMinutes = try values.decode(Int.self, forKey: .focusMinutes)
        goalEnabled = try values.decode(Bool.self, forKey: .goalEnabled)
        goalMinutes = try values.decode(Int.self, forKey: .goalMinutes)
        presets = try values.decode([Int].self, forKey: .presets)

        // Builds through 10 stored the old 5m default just like a user-selected 5m.
        let savedMinutes = try values.decode(Int.self, forKey: .breakMinutes)
        if values.contains(.breakPresets) {
            breakPresets = try values.decode([Int].self, forKey: .breakPresets)
            breakMinutes = savedMinutes
        } else if savedMinutes != 5 {
            breakMinutes = savedMinutes
        }
    }

    var dailyGoal: Int64? {
        guard goalEnabled, Self.validMinutes.contains(goalMinutes) else { return nil }
        return Int64(goalMinutes) * 60
    }

    func minutes(for kind: SessionKind) -> Int {
        kind.isBreak ? breakMinutes : focusMinutes
    }

    static func minutes(from input: String) -> Int? {
        guard let value = Int(input.trimmingCharacters(in: .whitespacesAndNewlines)),
            validMinutes.contains(value)
        else { return nil }
        return value
    }

    private(set) subscript(presetsFor kind: SessionKind) -> [Int] {
        get { kind.isBreak ? breakPresets : presets }
        set {
            if kind.isBreak {
                breakPresets = newValue
            } else {
                presets = newValue
            }
        }
    }

    func canAddPreset(_ minutes: Int, for kind: SessionKind) -> Bool {
        let timers = self[presetsFor: kind]
        return timers.count < Self.presetLimit && Self.validMinutes.contains(minutes) && !timers.contains(minutes)
    }

    mutating func addPreset(_ minutes: Int, for kind: SessionKind) {
        guard canAddPreset(minutes, for: kind) else { return }
        self[presetsFor: kind].append(minutes)
        self[presetsFor: kind].sort()
    }

    mutating func removePreset(_ minutes: Int, for kind: SessionKind) {
        self[presetsFor: kind].removeAll { $0 == minutes }
    }

    static func load(from defaults: UserDefaults, initialMinutes: Int = 30) -> Self {
        guard let data = defaults.data(forKey: "sessionSettings"),
            var settings = try? JSONDecoder().decode(Self.self, from: data),
            validMinutes.contains(settings.focusMinutes),
            validMinutes.contains(settings.breakMinutes),
            validMinutes.contains(settings.goalMinutes),
            settings.presets.allSatisfy(validMinutes.contains),
            settings.breakPresets.allSatisfy(validMinutes.contains)
        else {
            var settings = Self()
            settings.focusMinutes = initialMinutes
            return settings
        }
        // Earlier test builds accepted more timers than fit in the popover.
        settings.presets = Array(settings.presets.prefix(presetLimit))
        settings.breakPresets = Array(settings.breakPresets.prefix(presetLimit))
        return settings
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: "sessionSettings")
    }
}
