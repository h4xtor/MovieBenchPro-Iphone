import SwiftUI
import UIKit

// Design tokens for the dark movie-app look. The base colours follow section 7
// of docs/ARKITEKTUR.md; the extra shades, gradients and type helpers are
// shared by every screen so the app reads as one piece.
enum AppColors {
    static let background = Color(hex: 0x07080F)
    static let backgroundHigh = Color(hex: 0x0E1020)
    static let surface = Color(hex: 0x12162A)
    static let surfaceAlt = Color(hex: 0x1B2040)
    static let surfaceHigh = Color(hex: 0x262C56)
    static let accent = Color(hex: 0x7B5CFF)
    static let accentAlt = Color(hex: 0xC15BFF)
    static let accentSoft = Color(hex: 0x7B5CFF).opacity(0.16)
    static let gold = Color(hex: 0xFFC766)
    static let mint = Color(hex: 0x4FE3C1)
    static let text = Color(hex: 0xFFFFFF)
    static let textDim = Color(hex: 0xB8BEDB)
    static let textFaint = Color(hex: 0x7C84A8)
    static let danger = Color(hex: 0xFF9AAF)
    static let hairline = Color.white.opacity(0.08)
    static let hairlineStrong = Color.white.opacity(0.16)

    // Subtitle overlay background: #B0000000 (alpha B0 on black).
    static let subtitleBackground = Color(red: 0, green: 0, blue: 0, opacity: 0xB0 / 255.0)

    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accentAlt],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Warm gradient for favorites and "continue watching" bars.
    static var goldGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0xFFD27A), Color(hex: 0xFF9E5E)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Cool gradient for poster tiles, picked by a stable seed so the same
    /// entry always gets the same colours.
    static func posterGradient(seed: Int) -> LinearGradient {
        let palettes: [[Color]] = [
            [Color(hex: 0x3B2BC9), Color(hex: 0x8E3BE0)],
            [Color(hex: 0x0F5C8C), Color(hex: 0x2AB7C9)],
            [Color(hex: 0x7A1E5A), Color(hex: 0xD04E7A)],
            [Color(hex: 0x1E6B52), Color(hex: 0x49C98B)],
            [Color(hex: 0x8A3B12), Color(hex: 0xE08A3C)],
            [Color(hex: 0x2B2F77), Color(hex: 0x5F6BFF)]
        ]
        let colors = palettes[abs(seed) % palettes.count]
        return LinearGradient(
            colors: colors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension Color {
    init(hex: UInt32) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}

enum AppFonts {
    static func title(_ size: CGFloat = 28) -> Font {
        .system(size: size, weight: .heavy, design: .rounded)
    }

    static func heading(_ size: CGFloat = 19) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    static func body(_ size: CGFloat = 15) -> Font {
        .system(size: size, weight: .medium, design: .rounded)
    }

    static func caption(_ size: CGFloat = 12) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }

    static func mono(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .semibold, design: .monospaced)
    }
}

enum DanishFormatting {
    static func time(ms: Int) -> String {
        let totalSeconds = max(0, ms / 1000)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        if minutes >= 60 {
            let hours = minutes / 60
            let remainingMinutes = minutes % 60
            return String(format: "%d:%02d:%02d", hours, remainingMinutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    // Shift is stored in milliseconds; the UI shows one decimal with a
    // Danish decimal comma, for example "+0,3 s" or "-1,5 s".
    static func shift(ms: Int) -> String {
        let sign = ms < 0 ? "-" : "+"
        let tenths = (abs(ms) + 50) / 100
        let whole = tenths / 10
        let fraction = tenths % 10
        return "\(sign)\(whole),\(fraction) s"
    }
}
