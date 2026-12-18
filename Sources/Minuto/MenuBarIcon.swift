import SwiftUI

enum MenuBarIcon: String {
    case relay
    case pause = "pause.fill"
    case bell = "bell.fill"
    case goal = "party.popper.fill"
    case rest = "cup.and.saucer.fill"

    static let size = CGSize(width: 16, height: 16)

    @MainActor var image: Image {
        self == .relay ? Image(nsImage: Self.relayTemplate) : Image(systemName: rawValue)
    }

    @MainActor var mask: NSImage? {
        if self == .relay { return Self.relayTemplate }
        if self == .rest { return Self.breakTemplate }
        return symbolTemplate
    }

    @MainActor private static let breakTemplate = MenuBarIcon.rest.symbolTemplate

    @MainActor private var symbolTemplate: NSImage? {
        NSImage(systemSymbolName: rawValue, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: NSFont.systemFontSize, weight: .regular))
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
