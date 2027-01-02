import SwiftUI

// Root screen with the library and settings tabs. Also handles the
// launch arguments the UI tests use:
// -uiTestVideoSti <path>  open this file directly at launch
// -uiTestNulstil          delete saved history and favorites at launch
// -uiTestFremtvingFejl    load a deliberately invalid source
struct RootView: View {
    @StateObject private var library = LibraryStore()
    @AppStorage(SettingsKeys.standardSubtitleSize) private var standardSize: Int = 1

    @State private var playerRequest: PlayerRequest?
#if !IPHONE17
    @State private var webPlayerRequest: WebPlayerRequest?
#endif
    @State private var showingImport = false
    @State private var importMode: ImportMode = .video
    @State private var didHandleLaunchArguments = false

    var body: some View {
        TabView {
#if !IPHONE17
            CatalogView(
                library: library,
                onOpenSite: { site, url in
                    webPlayerRequest = WebPlayerRequest(siteName: site.name, url: url)
                }
            )
            .tabItem {
                Label("Katalog", systemImage: "safari")
            }
#endif

            BibliotekView(
                library: library,
                onOpenEntry: { entry in
                    open(entry)
                },
                onImportVideo: {
                    importMode = .video
                    showingImport = true
                },
                onImportLink: {
                    importMode = .link
                    showingImport = true
                }
            )
            .tabItem {
                Label("Bibliotek", systemImage: "play.rectangle")
            }

            SettingsView(library: library)
                .tabItem {
                    Label("Indstillinger", systemImage: "gearshape")
                }
        }
        .tint(AppColors.accent)
        .preferredColorScheme(.dark)
        .background(AppColors.background)
        .sheet(isPresented: $showingImport) {
            ImportView(
                library: library,
                initialMode: importMode,
                onPlayEntry: { entry in
                    showingImport = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        open(entry)
                    }
                }
            )
        }
        .fullScreenCover(item: $playerRequest) { request in
            PlayerView(
                request: request,
                library: library,
                defaultSubtitleSizeStep: standardSize
            )
        }
#if !IPHONE17
        .sheet(item: $webPlayerRequest) { request in
            WebPlayerView(
                request: request,
                library: library,
                defaultSubtitleSizeStep: standardSize,
                onPlayInApp: { playRequest in
                    webPlayerRequest = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        playerRequest = playRequest
                    }
                }
            )
        }
#endif
        .onAppear {
            handleLaunchArguments()
        }
    }

    private func open(_ entry: VideoEntry) {
        let url = library.resolvedURL(for: entry) ?? fallbackURL(for: entry)
        let subtitleURL = entry.subtitleBookmarkData.flatMap { LibraryStore.resolveBookmark($0) }
        playerRequest = PlayerRequest(
            entryID: entry.id,
            url: url,
            title: entry.title,
            startMs: entry.positionMs,
            subtitleShiftMs: entry.subtitleShiftMs,
            subtitleURL: subtitleURL
        )
    }

    private func fallbackURL(for entry: VideoEntry) -> URL {
        if let path = entry.pathString, !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        // Deliberately missing file: the player shows the Danish
        // fileUnreadable message instead of a black screen.
        return URL(fileURLWithPath: "/tmp/moviebenchpro-mangler.mp4")
    }

    private func handleLaunchArguments() {
        guard !didHandleLaunchArguments else { return }
        didHandleLaunchArguments = true

        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTestNulstil") {
            library.reset()
        }

        if let index = arguments.firstIndex(of: "-uiTestVideoSti"),
           index + 1 < arguments.count {
            let rawPath = arguments[index + 1]
            let url: URL
            if rawPath.hasPrefix("file://"), let parsed = URL(string: rawPath) {
                url = parsed
            } else {
                url = URL(fileURLWithPath: rawPath)
            }
            let bookmark = LibraryStore.makeMinimalBookmark(for: url)
            let baseName = url.deletingPathExtension().lastPathComponent
            let title = baseName.isEmpty ? url.lastPathComponent : baseName
            let entry = library.addFileEntry(
                title: title,
                pathString: url.path,
                bookmarkData: bookmark
            )
            let sibling = url.deletingLastPathComponent().appendingPathComponent("tekst.srt")
            let subtitleURL = FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
            playerRequest = PlayerRequest(
                entryID: entry.id,
                url: url,
                title: entry.title,
                startMs: entry.positionMs,
                subtitleShiftMs: entry.subtitleShiftMs,
                subtitleURL: subtitleURL
            )
        } else if arguments.contains("-uiTestFremtvingFejl") {
            playerRequest = PlayerRequest(
                entryID: nil,
                url: URL(fileURLWithPath: "/tmp/moviebenchpro-ugyldig.mp4"),
                title: "Ugyldig video",
                startMs: 0,
                subtitleShiftMs: 0,
                subtitleURL: nil
            )
        }
    }
}
