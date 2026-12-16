import SwiftUI

enum MenuBarIcon {
    case relay, pause, bell, rest

    static let size = CGSize(width: 16, height: 16)

    @MainActor var image: Image {
        switch self {
        case .relay: Image(nsImage: Self.relayTemplate)
        case .pause: Image(systemName: "pause.fill")
        case .bell: Image(systemName: "bell.fill")
        case .rest: Image(systemName: "cup.and.saucer.fill")
        }
    }

    // Keep the dot separate from the ring and hands at menu bar sizes.
    @MainActor private static let relayTemplate: NSImage = {
        let image = NSImage(size: size, flipped: true) { _ in
            NSColor.black.set()
            let center = NSPoint(x: 8, y: 8)
            let ring = NSBezierPath()
            ring.appendArc(withCenter: center, radius: 6.15, startAngle: -11, endAngle: 281)
            ring.lineWidth = 1.7
            ring.lineCapStyle = .round
            ring.stroke()

            NSBezierPath(ovalIn: NSRect(x: 11.1, y: 2.4, width: 2.5, height: 2.5)).fill()

            let hands = NSBezierPath()
            hands.move(to: NSPoint(x: 5.5, y: 6.6))
            hands.line(to: center)
            hands.line(to: NSPoint(x: 10.25, y: 5.75))
            hands.lineWidth = 1.55
            hands.lineCapStyle = .round
            hands.lineJoinStyle = .round
            hands.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
