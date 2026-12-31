import SwiftUI

// Library screen: history and favorites, stored on the device only.
// Dark card layout with poster thumbnails, a hero header and the same
// accessibility identifiers the UI tests rely on.
struct BibliotekView: View {
    @ObservedObject var library: LibraryStore
    var onOpenEntry: (VideoEntry) -> Void
    var onImportVideo: () -> Void
    var onImportLink: () -> Void

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(spacing: 0) {
                    header
                    content
                }
            }
            .navigationBarHidden(true)
        }
        .accessibilityIdentifier("skaerm.bibliotek")
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppColors.accentGradient)
                        .frame(width: 42, height: 42)
                    Image(systemName: "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                }
                .shadow(color: AppColors.accent.opacity(0.45), radius: 10, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Bibliotek")
                        .font(AppFonts.title(30))
                        .foregroundColor(AppColors.text)
                    Text("Film og serier samlet ét sted")
                        .font(AppFonts.body(13))
                        .foregroundColor(AppColors.textDim)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button(action: onImportVideo) {
                    Label("Åbn video", systemImage: "folder.fill")
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .accessibilityIdentifier("bibliotek.importvideo")

                Button(action: onImportLink) {
                    Label("Indsæt link", systemImage: "link")
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(SecondaryActionButtonStyle(fullWidth: true))
                .accessibilityIdentifier("bibliotek.importlink")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: - List

    private var content: some View {
        List {
            if library.entries.isEmpty {
                emptyState
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            Section {
                sectionHeader("Historik", count: library.historyEntries.count, id: "bibliotek.historik")
                ForEach(library.historyEntries) { entry in
                    entryRow(entry)
                }
                .onDelete { offsets in
                    library.deleteHistory(at: offsets)
                }
            } header: {
                EmptyView()
            }

            Section {
                sectionHeader("Favoritter", count: library.favoriteEntries.count, id: "bibliotek.favoritter")
                if library.favoriteEntries.isEmpty {
                    Text("Tryk på stjernen ved en video for at gemme den her.")
                        .font(AppFonts.body(13))
                        .foregroundColor(AppColors.textFaint)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .appCard(radius: 14, fill: AppColors.surface.opacity(0.75))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                }
                ForEach(library.favoriteEntries) { entry in
                    entryRow(entry)
                }
                .onDelete { offsets in
                    let favorites = library.favoriteEntries
                    for offset in offsets where favorites.indices.contains(offset) {
                        library.delete(entryID: favorites[offset].id)
                    }
                }
            } header: {
                EmptyView()
            }
        }
        .listStyle(.plain)
        .appListBackgroundClear()
    }

    private func sectionHeader(_ title: String, count: Int, id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title.uppercased())
                .font(AppFonts.caption(12))
                .tracking(1.4)
                .foregroundColor(AppColors.textFaint)
                .accessibilityIdentifier(id)
            PillBadge(text: "\(count)", tint: AppColors.accent)
            Spacer(minLength: 0)
        }
        .padding(.top, 10)
        .padding(.bottom, 2)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 4, leading: 18, bottom: 0, trailing: 16))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                Circle()
                    .fill(AppColors.accent.opacity(0.16))
                    .frame(width: 54, height: 54)
                Image(systemName: "film")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(AppColors.accentAlt)
            }
            Text("Tomt bibliotek")
                .font(AppFonts.heading(20))
                .foregroundColor(AppColors.text)
            Text("Der er ingen videoer endnu. Åbn en video eller indsæt et link for at komme i gang.")
                .font(AppFonts.body(14))
                .foregroundColor(AppColors.textDim)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("bibliotek.tom")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .appCard(radius: 20)
    }

    // MARK: - Entry row

    private func entryRow(_ entry: VideoEntry) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                PosterThumb(
                    title: entry.title,
                    seed: posterSeed(for: entry),
                    isLink: entry.kind != .file
                )
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.title)
                        .font(AppFonts.heading(16))
                        .foregroundColor(AppColors.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        PillBadge(
                            text: entry.kind == .file ? "FIL" : "LINK",
                            systemImage: entry.kind == .file ? "folder" : "link",
                            tint: entry.kind == .file ? AppColors.mint : AppColors.accentAlt
                        )
                        Text(detailText(for: entry))
                            .font(AppFonts.caption(12))
                            .foregroundColor(AppColors.textDim)
                            .lineLimit(1)
                    }
                    if let duration = entry.durationMs, duration > 0, entry.positionMs > 0 {
                        ContinueBar(progress: Double(entry.positionMs) / Double(duration))
                            .frame(height: 4)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onOpenEntry(entry)
            }

            Spacer(minLength: 4)

            Button {
                library.toggleFavorite(entryID: entry.id)
            } label: {
                Image(systemName: entry.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(entry.isFavorite ? AppColors.gold.opacity(0.18) : AppColors.surfaceAlt))
                    .overlay(
                        Circle().strokeBorder(
                            entry.isFavorite ? AppColors.gold.opacity(0.5) : AppColors.hairline,
                            lineWidth: 1
                        )
                    )
            }
            .foregroundColor(entry.isFavorite ? AppColors.gold : AppColors.textDim)
            .accessibilityLabel(entry.isFavorite ? "Fjern favorit" : "Markér som favorit")
            .accessibilityIdentifier("bibliotek.favorit.\(entry.id.uuidString)")
        }
        .padding(10)
        .appCard(radius: 16)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }

    private func posterSeed(for entry: VideoEntry) -> Int {
        var value = 0
        for scalar in entry.title.unicodeScalars {
            value = (value &* 31 &+ Int(scalar.value)) & 0x7FFF_FFFF
        }
        return value
    }

    private func detailText(for entry: VideoEntry) -> String {
        if entry.positionMs > 0 {
            if let duration = entry.durationMs, duration > 0 {
                return "Fortsæt ved \(DanishFormatting.time(ms: entry.positionMs)) af \(DanishFormatting.time(ms: duration))"
            }
            return "Fortsæt ved \(DanishFormatting.time(ms: entry.positionMs))"
        }
        return entry.kind == .file ? "Klar til afspilning" : "Link gemt"
    }
}

/// Thin progress strip under the title of a partly watched entry.
struct ContinueBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(AppColors.goldGradient)
                    .frame(width: max(4, geo.size.width * CGFloat(min(max(progress, 0), 1))))
            }
        }
    }
}
