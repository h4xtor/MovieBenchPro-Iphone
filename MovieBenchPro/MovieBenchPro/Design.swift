import SwiftUI

// Design tokens from section 7 of docs/ARKITEKTUR.md.
enum AppColors {
    static let background = Color(hex: 0x08090F)
    static let surface = Color(hex: 0x11152A)
    static let surfaceAlt = Color(hex: 0x1A2035)
    static let accent = Color(hex: 0x7B5CFF)
    static let accentAlt = Color(hex: 0x9151CC)
    static let text = Color(hex: 0xFFFFFF)
    static let textDim = Color(hex: 0xBCC2DE)
    static let danger = Color(hex: 0xFF9AAF)

    // Subtitle overlay background: #B0000000 (alpha B0 on black).
    static let subtitleBackground = Color(red: 0, green: 0, blue: 0, opacity: 0xB0 / 255.0)

    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accentAlt],
            startPoint: .leading,
            endPoint: .trailing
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

// Shared Danish formatting helpers for playback times and subtitle shift.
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
