import SwiftUI
import UIKit

// Flat dark design tokens: black canvas, two raised greys, one blue accent,
// white at three opacities, hairline separators. No gradients, no blur, no
// shadows — every surface is a solid fill so the screens stay cheap to draw.
enum AppColors {
    static let background = Color(hex: 0x000000)
    static let backgroundHigh = Color(hex: 0x000000)
    static let surface = Color(hex: 0x1C1C1E)
    static let surfaceAlt = Color(hex: 0x2C2C2E)
    static let surfaceHigh = Color(hex: 0x3A3A3C)
    static let accent = Color(hex: 0x0A84FF)
    static let accentAlt = Color(hex: 0x0A84FF)
    static let accentSoft = Color(hex: 0x0A84FF).opacity(0.16)
    static let gold = Color(hex: 0xFFD60A)
    static let mint = Color(hex: 0x30D158)
    static let text = Color.white.opacity(0.92)
    static let textDim = Color.white.opacity(0.55)
    static let textFaint = Color.white.opacity(0.32)
    static let danger = Color(hex: 0xFF453A)
    static let separator = Color.white.opacity(0.10)
    static let hairline = Color.white.opacity(0.10)
    static let hairlineStrong = Color.white.opacity(0.18)

    // Subtitle overlay background: #B0000000 (alpha B0 on black).
    static let subtitleBackground = Color(red: 0, green: 0, blue: 0, opacity: 0xB0 / 255.0)

    /// Flat poster tint per entry. Six solid dark tones, no gradient.
    private static let posterPalette: [Color] = [
        Color(hex: 0x2F3A8F), Color(hex: 0x155E75), Color(hex: 0x7A2E5A),
        Color(hex: 0x256B4F), Color(hex: 0x8A4B1E), Color(hex: 0x4B3A8F)
    ]

    static func posterColor(seed: Int) -> Color {
        posterPalette[abs(seed) % posterPalette.count]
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

// System SF faces only, no custom or rounded designs.
enum AppFonts {
    static func title(_ size: CGFloat = 28) -> Font {
        .system(size: size, weight: .bold)
    }

    static func heading(_ size: CGFloat = 19) -> Font {
        .system(size: size, weight: .semibold)
    }

    static func body(_ size: CGFloat = 15) -> Font {
        .system(size: size, weight: .regular)
    }

    static func caption(_ size: CGFloat = 12) -> Font {
        .system(size: size, weight: .medium)
    }

    static func mono(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .medium).monospacedDigit()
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
