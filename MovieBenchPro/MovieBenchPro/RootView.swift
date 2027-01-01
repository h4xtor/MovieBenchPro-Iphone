import SwiftUI
import UIKit

// Root screen: Cinejoy browser first, then library and settings.
// Launch arguments the UI tests use:
// -uiTestVideoSti <path>  open this file directly at launch
// -uiTestNulstil          delete saved history and favorites at launch
// -uiTestFremtvingFejl    load a deliberately invalid source
struct RootView: View {
    @StateObject private var library = LibraryStore()
    @AppStorage(SettingsKeys.standardSubtitleSize) private var standardSize: Int = 1

    // 0 = Cinejoy, 1 = Bibliotek, 2 = Indstillinger.
    @State private var selectedTab = 0
    @State private var playerRequest: PlayerRequest?
    @State private var browserRequest = WebPlayerRequest(
        siteName: Catalog.defaultSiteName,
        url: Catalog.defaultURL
    )
    @State private var showingImport = false
    @State private var importMode: ImportMode = .video
    @State private var didHandleLaunchArguments = false

    init() {
        Self.configureBars()
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            WebPlayerView(
                request: browserRequest,
                library: library,
                defaultSubtitleSizeStep: standardSize,
                onPlayInApp: { playRequest in
                    playerRequest = playRequest
                }
            )
            .tabItem {
                Label("Cinejoy", systemImage: "play.tv.fill")
            }
            .tag(0)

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
                Label("Bibliotek", systemImage: "square.stack.fill")
            }
            .tag(1)

            SettingsView(library: library)
                .tabItem {
                    Label("Indstillinger", systemImage: "gearshape.fill")
                }
                .tag(2)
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

        // UI tests drive the app through launch arguments and expect to land
        // on the library (or straight in the player), never on the browser tab.
        let isUITest = arguments.contains("-uiTestNulstil")
            || arguments.contains("-uiTestVideoSti")
            || arguments.contains("-uiTestFremtvingFejl")
        if isUITest {
            selectedTab = 1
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

    /// Dark, slightly lifted tab bar and transparent navigation bars so the
    /// black canvas shows through on every screen. Flat colours only.
    private static func configureBars() {
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor.black
        tab.shadowColor = UIColor.white.withAlphaComponent(0.10)

        let normalText = UIColor.white.withAlphaComponent(0.55)
        let selected = UIColor(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0, alpha: 1)
        let item = tab.stackedLayoutAppearance
        item.normal.iconColor = normalText
        item.normal.titleTextAttributes = [.foregroundColor: normalText]
        item.selected.iconColor = selected
        item.selected.titleTextAttributes = [.foregroundColor: selected]

        UITabBar.appearance().standardAppearance = tab
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = tab
        }

        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor.black
        nav.shadowColor = UIColor.white.withAlphaComponent(0.10)
        nav.titleTextAttributes = [.foregroundColor: UIColor.white.withAlphaComponent(0.92)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white.withAlphaComponent(0.92)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }
}
