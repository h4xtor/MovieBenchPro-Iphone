import SwiftUI
import UIKit

extension View {
    /// Makes a List transparent so the black canvas shows through on both the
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

/// Flat canvas: a single solid black fill, nothing layered on top.
struct AppBackground: View {
    var body: some View {
        AppColors.background
            .ignoresSafeArea()
    }
}

extension View {
    /// Solid raised card with a hairline separator border. No shadow.
    func appCard(radius: CGFloat = 12, fill: Color = AppColors.surface) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(AppColors.separator, lineWidth: 0.5)
        )
    }

    /// Solid raised chip for icon and secondary buttons on the player chrome.
    func flatChip(radius: CGFloat = 10) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(AppColors.surfaceAlt)
        )
    }
}

/// Filled accent button for the one main action on a screen.
struct PrimaryActionButtonStyle: ButtonStyle {
    var fullWidth: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFonts.heading(16))
            .foregroundColor(.white)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 46)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppColors.accent)
            )
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// Quiet secondary button: raised grey fill, no border.
struct SecondaryActionButtonStyle: ButtonStyle {
    var fullWidth: Bool = false
    var tint: Color = AppColors.text

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFonts.body(15))
            .foregroundColor(tint)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 46)
            .padding(.horizontal, 14)
            .flatChip(radius: 12)
            .opacity(configuration.isPressed ? 0.65 : 1)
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
                Image(systemName: systemImage).font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(AppFonts.caption(11))
                .lineLimit(1)
        }
        .foregroundColor(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.16)))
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
                .foregroundColor(AppColors.textDim)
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

/// Flat thumbnail: a solid tinted square with the title's initials and a small
/// kind glyph. Same seed always gives the same colour.
struct PosterThumb: View {
    let title: String
    let seed: Int
    var isLink: Bool = false
    var width: CGFloat = 64
    var height: CGFloat = 48

    private var initials: String {
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let letters = words.prefix(2).compactMap { $0.first }.map(String.init).joined()
        return letters.isEmpty ? "MB" : letters.uppercased()
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppColors.posterColor(seed: seed))
            Text(initials)
                .font(AppFonts.heading(17))
                .foregroundColor(.white.opacity(0.92))
            VStack {
                HStack {
                    Spacer()
                    Image(systemName: isLink ? "link" : "film")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.white.opacity(0.75))
                }
                Spacer()
            }
            .padding(5)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
