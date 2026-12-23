import SwiftUI

// Library screen: history and favorites, stored on the device only.
struct BibliotekView: View {
    @ObservedObject var library: LibraryStore
    var onOpenEntry: (VideoEntry) -> Void
    var onImportVideo: () -> Void
    var onImportLink: () -> Void

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button(action: onImportVideo) {
                        Label("Åbn video", systemImage: "folder")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("bibliotek.importvideo")
                    .background(AppColors.accentGradient)
                    .foregroundColor(AppColors.text)
                    .cornerRadius(12)

                    Button(action: onImportLink) {
                        Label("Indsæt link", systemImage: "link")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("bibliotek.importlink")
                    .background(AppColors.surfaceAlt)
                    .foregroundColor(AppColors.text)
                    .cornerRadius(12)
                }
                .padding(16)

                List {
                    if library.entries.isEmpty {
                        Text("Der er ingen videoer endnu. Åbn en video eller indsæt et link for at komme i gang.")
                            .foregroundColor(AppColors.textDim)
                            .accessibilityIdentifier("bibliotek.tom")
                    }

                    Section(header: Text("Historik")) {
                        ForEach(library.historyEntries) { entry in
                            entryRow(entry)
                        }
                        .onDelete { offsets in
                            library.deleteHistory(at: offsets)
                        }
                    }
                    .accessibilityIdentifier("bibliotek.historik")

                    Section(header: Text("Favoritter")) {
                        ForEach(library.favoriteEntries) { entry in
                            entryRow(entry)
                        }
                        .onDelete { offsets in
                            let favorites = library.favoriteEntries
                            for offset in offsets where favorites.indices.contains(offset) {
                                library.delete(entryID: favorites[offset].id)
                            }
                        }
                    }
                    .accessibilityIdentifier("bibliotek.favoritter")
                }
                .listStyle(.plain)
            }
            .background(AppColors.background)
            .navigationTitle("Bibliotek")
        }
        .accessibilityIdentifier("skaerm.bibliotek")
    }

    private func entryRow(_ entry: VideoEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .foregroundColor(AppColors.text)
                    .lineLimit(1)
                Text(detailText(for: entry))
                    .font(.caption)
                    .foregroundColor(AppColors.textDim)
                    .lineLimit(1)
                if let duration = entry.durationMs, duration > 0, entry.positionMs > 0 {
                    ProgressView(value: Double(entry.positionMs), total: Double(duration))
                        .tint(AppColors.accent)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onOpenEntry(entry)
            }

            Spacer()

            Button {
                library.toggleFavorite(entryID: entry.id)
            } label: {
                Image(systemName: entry.isFavorite ? "star.fill" : "star")
                    .frame(width: 44, height: 44)
            }
            .foregroundColor(entry.isFavorite ? AppColors.accent : AppColors.textDim)
            .accessibilityLabel(entry.isFavorite ? "Fjern favorit" : "Markér som favorit")
            .accessibilityIdentifier("bibliotek.favorit.\(entry.id.uuidString)")
        }
        .listRowBackground(AppColors.surface)
    }

    private func detailText(for entry: VideoEntry) -> String {
        let kindText = entry.kind == .file ? "Fil" : "Link"
        if entry.positionMs > 0 {
            if let duration = entry.durationMs, duration > 0 {
                return "\(kindText) · Fortsæt ved \(DanishFormatting.time(ms: entry.positionMs)) af \(DanishFormatting.time(ms: duration))"
            }
            return "\(kindText) · Fortsæt ved \(DanishFormatting.time(ms: entry.positionMs))"
        }
        return kindText
    }
}
