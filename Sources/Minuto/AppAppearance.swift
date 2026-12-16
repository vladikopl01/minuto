import AppKit
import SwiftUI

extension Color {
    // macOS 26's Orange accent differs from SwiftUI's .orange. These sRGB values
    // match a native prominent button without changing the user's accent for Focus.
    static let breakAccent = Color(.sRGB, red: 247 / 255, green: 130 / 255, blue: 27 / 255)

    static func breakActionFill(for scheme: ColorScheme, contrast: ColorSchemeContrast) -> Color {
        guard contrast == .increased else { return .breakAccent }
        return scheme == .dark
            ? Color(.sRGB, red: 183 / 255, green: 93 / 255, blue: 17 / 255)
            : Color(.sRGB, red: 189 / 255, green: 86 / 255, blue: 0)
    }
}

enum AppAppearance: String {
    case system
    case light
    case dark

    var nativeAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
