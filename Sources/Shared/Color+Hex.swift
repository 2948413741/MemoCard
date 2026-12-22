import SwiftUI
import MemoCardCore

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (99, 102, 241)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

extension StickyColor {
    func surfaceColor(for scheme: ColorScheme) -> Color {
        Color(hex: scheme == .dark ? darkHex : lightHex)
    }

    var accentColor: Color {
        Color(hex: accentHex)
    }
}

extension MasteryLevel {
    var tintColor: Color {
        switch self {
        case .unfamiliar: return Color(hex: "#E03131")
        case .vague: return Color(hex: "#F08C00")
        case .familiar: return Color(hex: "#1971C2")
        case .mastered: return Color(hex: "#2B8A3E")
        }
    }
}
