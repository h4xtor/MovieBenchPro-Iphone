import Foundation

/// Finds Danish subtitles for playback and Cast. Order of preference:
/// 1. Already-loaded cues in the player (user's own file or captured VTT).
/// 2. Danish subtitle from OpenSubtitles by title (requires the user's key).
/// 3. English subtitle from OpenSubtitles by title, translated to Danish
///    directly on the device via SubtitleTranslator.
/// 4. No cues (caller keeps playing without subtitles; never a false
///    "Dansk aktiv" on the TV).
///
/// The English search is implemented here (instead of extending
/// OpenSubtitlesClient) so the Cast/subtitle feature stays inside its own
/// files; it uses the same Keychain key and REST API.
public enum SubtitleResolver {

    struct Resolution {
        let cues: [SubtitleCue]
        let origin: Origin

        enum Origin: Equatable {
            case existing
            case danish
            case translatedFromEnglish
            case none
        }

        var isEmpty: Bool { cues.isEmpty }
    }

    private static let searchEndpoint = "https://api.opensubtitles.com/api/v1/subtitles"
    private static let userAgent = "MovieBenchPro-iOS v1.0"

    /// Resolves Danish cues for `title` when the player has no cues loaded.
    /// Returns `.existing` immediately if `currentCues` is non-empty so a
    /// user-supplied subtitle is never overwritten.
    static func resolveDanishCues(
        for title: String,
        currentCues: [SubtitleCue]
    ) async -> Resolution {
        if !currentCues.isEmpty {
            return Resolution(cues: currentCues, origin: .existing)
        }
        let query = searchQuery(from: title)
        guard !query.isEmpty, OpenSubtitlesClient.hasApiKey else {
            return Resolution(cues: [], origin: .none)
        }

        if let danish = await firstAvailableCues(language: "da", query: query) {
            return Resolution(cues: danish, origin: .danish)
        }
        if let english = await firstAvailableCues(language: "en", query: query) {
            let translated = await SubtitleTranslator.translateToDanish(english)
            return Resolution(cues: translated, origin: .translatedFromEnglish)
        }
        return Resolution(cues: [], origin: .none)
    }

    // MARK: - Remote subtitle file (web player handoff)

    /// Fetches and parses a subtitle URL captured by the web player.
    ///
    /// WebPlayerModel should resolve relative captured URLs against the web
    /// view's current URL BEFORE calling this, e.g.:
    /// `URL(string: capturedHref, relativeTo: webView.url)?.absoluteURL`.
    /// This helper also accepts a relative `href` + `baseURL` pair and
    /// resolves it itself. Cookies for the request's domain are attached
    /// automatically by URLSession.shared (same-origin session cookies).
    static func fetchCues(href: String, relativeTo baseURL: URL?) async -> [SubtitleCue] {
        let resolved: URL?
        if let direct = URL(string: href), direct.scheme != nil {
            resolved = direct
        } else if let baseURL {
            resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL
        } else {
            resolved = URL(string: href)
        }
        guard let url = resolved else { return [] }
        return await fetchCues(at: url)
    }

    /// Fetches an absolute subtitle URL and parses SRT/VTT bytes.
    static func fetchCues(at url: URL) async -> [SubtitleCue] {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return []
            }
            return (try? SubtitleParser.parse(data: data)) ?? []
        } catch {
            return []
        }
    }

    // MARK: - OpenSubtitles search

    private static func firstAvailableCues(language: String, query: String) async -> [SubtitleCue]? {
        let results: [SubtitleSearchResult]
        if language == "da" {
            results = (try? await OpenSubtitlesClient.searchDanishSubtitles(query: query)) ?? []
        } else {
            results = (try? await searchSubtitles(query: query, language: language)) ?? []
        }
        for result in results.prefix(3) {
            if let cues = try? await OpenSubtitlesClient.downloadAndParse(result: result), !cues.isEmpty {
                return cues
            }
        }
        return nil
    }

    /// English (or any language) search using the user's own API key.
    private static func searchSubtitles(query: String, language: String) async throws -> [SubtitleSearchResult] {
        guard let apiKey = KeychainHelper.readKey(), !apiKey.isEmpty else {
            throw OpenSubtitlesClient.SubtitleSearchError.missingKey
        }
        var components = URLComponents(string: searchEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "languages", value: language)
        ]
        guard let url = components?.url else {
            throw OpenSubtitlesClient.SubtitleSearchError.searchFailed
        }
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "Api-Key")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw OpenSubtitlesClient.SubtitleSearchError.searchFailed
        }
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        return decoded.data.map { $0.toResult() }
    }

    // Minimal wire models mirroring OpenSubtitlesClient's private ones.
    private struct SearchResponse: Decodable {
        let data: [SearchItem]
    }

    private struct SearchItem: Decodable {
        let id: StringOrInt
        let attributes: Attributes

        struct StringOrInt: Decodable {
            let value: Int
            init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let intValue = try? container.decode(Int.self) {
                    value = intValue
                } else if let stringValue = try? container.decode(String.self),
                          let parsed = Int(stringValue) {
                    value = parsed
                } else {
                    value = 0
                }
            }
        }

        struct Attributes: Decodable {
            let language: String?
            let files: [FileInfo]?
            let release: String?
            struct FileInfo: Decodable {
                let file_id: Int
                let file_name: String?
                let format: String?
            }
        }

        func toResult() -> SubtitleSearchResult {
            let file = attributes.files?.first
            return SubtitleSearchResult(
                id: id.value,
                fileId: file?.file_id ?? 0,
                fileName: file?.file_name ?? attributes.release ?? "",
                language: attributes.language ?? "",
                release: attributes.release ?? "",
                format: file?.format ?? "",
                downloadCount: 0
            )
        }
    }

    /// Builds a clean OpenSubtitles search phrase from a film title; strips
    /// file extensions, tags, release noise and keeps year/season/episode.
    static func searchQuery(from title: String) -> String {
        let parsed = TitleParser.parse(raw: title, fallback: title)
        var query = parsed.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            query = title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        query = query.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        if parsed.isSeries {
            query += String(format: " S%02dE%02d", parsed.season, parsed.episode)
        } else if !parsed.year.isEmpty {
            query += " " + parsed.year
        }
        return query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
