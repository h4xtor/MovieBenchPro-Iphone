import SwiftUI
import UIKit

extension View {
    /// Makes a List transparent so `AppBackground` shows through on both the
    /// iOS 16 and the iOS 15 SDK paths.
    @ViewBuilder
    func appListBackgroundClear() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self.onAppear {
                UITableView.appearance().backgroundColor = .clear
            }
        }
    }
}

// Shared building blocks for the dark movie-app look. Kept small and
// stateless so every screen composes the same background, cards and pills.

/// Full-bleed dark backdrop with two soft colour glows. Sits behind every
/// screen so the surface cards float instead of touching a flat black wall.
struct AppBackground: View {
    var body: some View {
        ZStack {
            AppColors.background
            LinearGradient(
                colors: [AppColors.backgroundHigh, AppColors.background],
                startPoint: .top,
                endPoint: .bottom
            )
            Circle()
                .fill(AppColors.accent.opacity(0.28))
                .frame(width: 340, height: 340)
                .blur(radius: 110)
                .offset(x: -120, y: -260)
            Circle()
                .fill(AppColors.accentAlt.opacity(0.18))
                .frame(width: 300, height: 300)
                .blur(radius: 120)
                .offset(x: 140, y: 320)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Rounded dark surface with a hairline border and a soft drop shadow.
    func appCard(radius: CGFloat = 18, fill: Color = AppColors.surface) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(AppColors.hairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 12, x: 0, y: 6)
    }

    /// Glass chip used for secondary icon buttons on the player chrome.
    func glassChip(radius: CGFloat = 14) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(AppColors.surfaceAlt.opacity(0.9))
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(AppColors.hairlineStrong, lineWidth: 1)
        )
    }
}

/// Filled purple gradient button for the one main action on a screen.
struct PrimaryActionButtonStyle: ButtonStyle {
    var fullWidth: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFonts.heading(16))
            .foregroundColor(AppColors.text)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 48)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppColors.accentGradient)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: AppColors.accent.opacity(0.35), radius: 10, x: 0, y: 5)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}

/// Quiet secondary button: dark chip with a hairline border.
struct SecondaryActionButtonStyle: ButtonStyle {
    var fullWidth: Bool = false
    var tint: Color = AppColors.text

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFonts.body(14))
            .foregroundColor(tint)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .padding(.horizontal, 14)
            .glassChip()
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Small rounded label such as "FIL", "LINK" or "TEKST TIL".
struct PillBadge: View {
    let text: String
    var systemImage: String?
    var tint: Color = AppColors.textDim

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 10, weight: .bold))
            }
            Text(text)
                .font(AppFonts.caption(11))
                .lineLimit(1)
        }
        .foregroundColor(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(0.14)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 1))
    }
}

/// Section heading with an optional trailing accessory.
struct SectionTitle<Accessory: View>: View {
    let text: String
    let accessory: Accessory

    init(_ text: String, @ViewBuilder accessory: () -> Accessory) {
        self.text = text
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text.uppercased())
                .font(AppFonts.caption(12))
                .tracking(1.4)
                .foregroundColor(AppColors.textFaint)
            Spacer(minLength: 0)
            accessory
        }
    }
}

extension SectionTitle where Accessory == EmptyView {
    init(_ text: String) {
        self.init(text) { EmptyView() }
    }
}

/// Poster-style thumbnail: gradient square with a film glyph and a play badge.
/// Deterministic colours per seed so a library entry keeps its look.
struct PosterThumb: View {
    let title: String
    let seed: Int
    var isLink: Bool = false
    var width: CGFloat = 76
    var height: CGFloat = 54

    private var initials: String {
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let letters = words.prefix(2).compactMap { $0.first }.map(String.init).joined()
        return letters.isEmpty ? "MB" : letters.uppercased()
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppColors.posterGradient(seed: seed))
            Text(initials)
                .font(AppFonts.title(20))
                .foregroundColor(.white.opacity(0.9))
                .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 2)
            VStack {
                HStack {
                    Spacer()
                    Image(systemName: isLink ? "link" : "film")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(5)
                        .background(Circle().fill(Color.black.opacity(0.28)))
                }
                Spacer()
            }
            .padding(6)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
    }
}
