import Foundation

// One library entry. Files keep a minimal bookmark so the security-scoped
// URL from the file picker can be resolved again in a later session.
struct VideoEntry: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case file
        case link
    }

    var id: UUID
    var title: String
    var kind: Kind
    var urlString: String?
    var pathString: String?
    var bookmarkData: Data?
    var positionMs: Int
    var durationMs: Int?
    var isFavorite: Bool
    var lastPlayedAt: Date
    var subtitleShiftMs: Int
    var subtitleBookmarkData: Data?
    var subtitleFileName: String?

    init(
        title: String,
        kind: Kind,
        urlString: String? = nil,
        pathString: String? = nil,
        bookmarkData: Data? = nil
    ) {
        self.id = UUID()
        self.title = title
        self.kind = kind
        self.urlString = urlString
        self.pathString = pathString
        self.bookmarkData = bookmarkData
        self.positionMs = 0
        self.durationMs = nil
        self.isFavorite = false
        self.lastPlayedAt = Date()
        self.subtitleShiftMs = 0
        self.subtitleBookmarkData = nil
        self.subtitleFileName = nil
    }
}

// History, favorites and resume positions as Codable JSON in
// Application Support, on the device only (section 6).
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var entries: [VideoEntry] = []

    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let folder = support.appendingPathComponent("MovieBenchPro", isDirectory: true)
        self.fileURL = folder.appendingPathComponent("library.json", isDirectory: false)
        load()
    }

    var historyEntries: [VideoEntry] {
        entries.sorted { $0.lastPlayedAt > $1.lastPlayedAt }
    }

    var favoriteEntries: [VideoEntry] {
        historyEntries.filter { $0.isFavorite }
    }

    func entry(id: UUID) -> VideoEntry? {
        entries.first { $0.id == id }
    }

    @discardableResult
    func addFileEntry(title: String, pathString: String, bookmarkData: Data?) -> VideoEntry {
        if let index = entries.firstIndex(where: { $0.kind == .file && $0.pathString == pathString }) {
            entries[index].title = title
            entries[index].bookmarkData = bookmarkData
            entries[index].lastPlayedAt = Date()
            save()
            return entries[index]
        }
        var entry = VideoEntry(title: title, kind: .file, pathString: pathString, bookmarkData: bookmarkData)
        entry.lastPlayedAt = Date()
        entries.append(entry)
        save()
        return entry
    }

    @discardableResult
    func addLinkEntry(url: URL, title: String) -> VideoEntry {
        let urlString = url.absoluteString
        if let index = entries.firstIndex(where: { $0.kind == .link && $0.urlString == urlString }) {
            entries[index].title = title
            entries[index].lastPlayedAt = Date()
            save()
            return entries[index]
        }
        var entry = VideoEntry(title: title, kind: .link, urlString: urlString)
        entry.lastPlayedAt = Date()
        entries.append(entry)
        save()
        return entry
    }

    func resolvedURL(for entry: VideoEntry) -> URL? {
        switch entry.kind {
        case .link:
            guard let value = entry.urlString else { return nil }
            return URL(string: value)
        case .file:
            if let bookmark = entry.bookmarkData,
               let url = Self.resolveBookmark(bookmark) {
                return url
            }
            guard let path = entry.pathString else { return nil }
            return URL(fileURLWithPath: path)
        }
    }

    func recordPosition(entryID: UUID, positionMs: Int, durationMs: Int?) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        let clamped = max(0, positionMs)
        entries[index].positionMs = clamped
        if let durationMs, durationMs > 0 {
            entries[index].durationMs = durationMs
        }
        entries[index].lastPlayedAt = Date()
        save()
    }

    func setSubtitleShift(entryID: UUID, shiftMs: Int) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        entries[index].subtitleShiftMs = max(-60_000, min(60_000, shiftMs))
        save()
    }

    func setSubtitleFile(entryID: UUID, bookmarkData: Data?, fileName: String?) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        entries[index].subtitleBookmarkData = bookmarkData
        entries[index].subtitleFileName = fileName
        save()
    }

    func toggleFavorite(entryID: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        entries[index].isFavorite.toggle()
        save()
    }

    func delete(entryID: UUID) {
        entries.removeAll { $0.id == entryID }
        save()
    }

    // MARK: - Catalogue recents (site names, most recent first)

    private static let recentsKey = "katalogSenestBrugte"

    func recentSiteNames() -> [String] {
        UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? []
    }

    func pushRecentSite(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var names = recentSiteNames().filter { $0 != trimmed }
        names.insert(trimmed, at: 0)
        UserDefaults.standard.set(Array(names.prefix(12)), forKey: Self.recentsKey)
        objectWillChange.send()
    }

    func deleteHistory(at offsets: IndexSet) {
        let targets = offsets.map { historyEntries[$0].id }
        entries.removeAll { targets.contains($0.id) }
        save()
    }

    // Used by -uiTestNulstil and by "Slet historik og favoritter".
    func reset() {
        entries = []
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func resolveBookmark(_ data: Data) -> URL? {
        var stale = false
        return try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
    }

    // Creates a minimal bookmark while security-scoped access is held.
    static func makeMinimalBookmark(for url: URL) -> Data? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try? url.bookmarkData(options: .minimalBookmark)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([VideoEntry].self, from: data) {
            entries = decoded
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        let folder = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
    }
}
