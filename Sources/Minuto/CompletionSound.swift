import AppKit
import Observation

enum CompletionSound: String, CaseIterable {
    case off = "Off"
    case notification = "Default notification"
    case system = "System alert"
    case relay = "Relay"
    case ripple = "Ripple"
    case dusk = "Dusk"
    case custom = "Custom"
    case basso = "Basso"
    case blow = "Blow"
    case bottle = "Bottle"
    case frog = "Frog"
    case funk = "Funk"
    case glass = "Glass"
    case hero = "Hero"
    case morse = "Morse"
    case ping = "Ping"
    case pop = "Pop"
    case purr = "Purr"
    case sosumi = "Sosumi"
    case submarine = "Submarine"
    case tink = "Tink"

    static let standard: [Self] = [.off, .notification, .system]
    static let originals: [Self] = [.relay, .ripple, .dusk]
    static let macAlerts = allCases.filter { !standard.contains($0) && !originals.contains($0) && $0 != .custom }
}

@MainActor
@Observable
final class CompletionAudio: NSObject, NSSoundDelegate {
    let customFile: URL
    private let resources: URL?
    private var current: NSSound?
    var isPlaying: Bool { current != nil }

    init(customFile: URL, resources: URL? = Bundle.main.resourceURL) {
        self.customFile = customFile
        self.resources = resources
    }

    func stop() {
        current?.delegate = nil
        current?.stop()
        current = nil
    }

    func sound(_ sound: NSSound, didFinishPlaying success: Bool) {
        if current === sound, !sound.isPlaying {
            sound.delegate = nil
            current = nil
        }
    }

    func play(_ choice: CompletionSound) throws {
        stop()
        switch choice {
        case .off, .notification:
            return
        case .system:
            NSSound.beep()
        default:
            guard let sound = load(choice) else { throw CocoaError(.fileReadCorruptFile) }
            sound.delegate = self
            current = sound
            guard sound.play() else {
                stop()
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }

    func load(_ choice: CompletionSound) -> NSSound? {
        if choice == .custom { return NSSound(contentsOf: customFile, byReference: true) }
        if CompletionSound.originals.contains(choice) {
            guard let file = resources?.appending(path: "Sounds/\(choice.rawValue).wav") else { return nil }
            return NSSound(contentsOf: file, byReference: true)
        }
        return NSSound(named: NSSound.Name(choice.rawValue))
    }

    // Keep one local copy so moving the source or disconnecting its drive doesn't mute the timer.
    @concurrent
    static func importFile(from source: URL, to destination: URL) async throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: source, options: .mappedIfSafe)
        guard let sound = NSSound(data: data), sound.duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
    }
}
