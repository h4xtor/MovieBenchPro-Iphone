import SwiftUI
import UniformTypeIdentifiers

enum ImportMode {
    case video
    case link
}

// Import screen: pick a video file, or paste a video link.
struct ImportView: View {
    @ObservedObject var library: LibraryStore
    var initialMode: ImportMode
    var onPlayEntry: (VideoEntry) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var linkText = ""
    @State private var errorText: String?
    @State private var showingFilePicker: Bool

    init(
        library: LibraryStore,
        initialMode: ImportMode,
        onPlayEntry: @escaping (VideoEntry) -> Void
    ) {
        _library = ObservedObject(wrappedValue: library)
        self.initialMode = initialMode
        self.onPlayEntry = onPlayEntry
        _showingFilePicker = State(initialValue: initialMode == .video)
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(alignment: .leading, spacing: 16) {
                    Text("Åbn en videofil, eller indsæt et link til en MP4-, MOV- eller HLS-video.")
                        .font(AppFonts.body(14))
                        .foregroundColor(AppColors.textDim)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        showingFilePicker = true
                    } label: {
                        Label("Vælg videofil", systemImage: "folder")
                            .font(AppFonts.body(15))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .accessibilityIdentifier("import.vaelgfil")
                    .background(AppColors.surfaceAlt)
                    .foregroundColor(AppColors.text)
                    .cornerRadius(12)

                    TextField("Indsæt videolink", text: $linkText)
                        .accessibilityIdentifier("import.linkfelt")
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .font(AppFonts.body(15))
                        .padding(12)
                        .background(AppColors.surface)
                        .foregroundColor(AppColors.text)
                        .cornerRadius(12)

                    if let errorText {
                        Text(errorText)
                            .font(AppFonts.body(14))
                            .foregroundColor(AppColors.danger)
                            .accessibilityIdentifier("import.fejl")
                    }

                    Button {
                        playLink()
                    } label: {
                        Text("Afspil link")
                            .font(AppFonts.heading(16))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .accessibilityIdentifier("import.aabnlink")
                    .background(AppColors.accent)
                    .foregroundColor(.white)
                    .cornerRadius(12)

                    Spacer()
                }
                .padding(16)
            }
            .navigationTitle("Importér video")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuller") {
                        dismiss()
                    }
                    .foregroundColor(AppColors.text)
                }
            }
        }
        .accessibilityIdentifier("skaerm.import")
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: Self.videoContentTypes
        ) { result in
            handlePickedFile(result)
        }
    }

    private static var videoContentTypes: [UTType] {
        [
            UTType(filenameExtension: "mp4") ?? .movie,
            UTType(filenameExtension: "mov") ?? .movie,
            UTType(filenameExtension: "m3u8") ?? .plainText,
            .movie
        ]
    }

    private func handlePickedFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else {
            return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            errorText = AppPlaybackError.fileUnreadable.message
            return
        }
        if AppPlaybackError.hasUnsupportedExtension(url) {
            errorText = AppPlaybackError.unsupportedFormat.message
            return
        }
        let bookmark = try? url.bookmarkData(options: .minimalBookmark)
        let baseName = url.deletingPathExtension().lastPathComponent
        let title = baseName.isEmpty ? url.lastPathComponent : baseName
        let entry = library.addFileEntry(
            title: title,
            pathString: url.path,
            bookmarkData: bookmark
        )
        onPlayEntry(entry)
    }

    private func playLink() {
        let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            errorText = AppPlaybackError.httpError.message
            return
        }
        if AppPlaybackError.hasUnsupportedExtension(url) {
            errorText = AppPlaybackError.unsupportedFormat.message
            return
        }
        let last = url.deletingPathExtension().lastPathComponent
        let title = last.isEmpty ? (url.host ?? "Video fra link") : last
        errorText = nil
        let entry = library.addLinkEntry(url: url, title: title)
        onPlayEntry(entry)
    }
}
