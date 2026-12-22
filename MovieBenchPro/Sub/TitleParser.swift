import Foundation

/// Title / year / season / episode pulled out of whatever the page gives us,
/// ported from the Android app's `TitleParser.java`. Every signal is optional:
/// pages are inconsistent, so a missing piece stays empty or zero.
public struct ParsedTitle: Equatable, Sendable {
    public var title: String
    public var year: String
    public var season: Int
    public var episode: Int
    /// IMDb id (`tt` + digits) when one shows up in the text.
    public var imdb: String

    public init(title: String, year: String = "", season: Int = 0, episode: Int = 0, imdb: String = "") {
        self.title = title
        self.year = year
        self.season = season
        self.episode = episode
        self.imdb = imdb
    }

    /// Series get season/episode searches; films get year/movie searches.
    public var isSeries: Bool { season > 0 || episode > 0 }

    /// Human label used in dialogs and cast metadata.
    public var label: String {
        var text = title.isEmpty ? "Ukendt titel" : title
        if season > 0 && episode > 0 {
            text += String(format: " S%02dE%02d", season, episode)
        } else if !year.isEmpty {
            text += " (\(year))"
        }
        return text
    }
}

public enum TitleParser {

    // MARK: - Patterns

    private static let sE = #"(?i)\bs(\d{1,2})[\s._:-]*e(\d{1,3})\b"#
    private static let nxNN = #"(?i)\b(\d{1,2})x(\d{2,3})\b"#
    private static let wordSeason = #"(?i)season\s*(\d{1,2})\s*(?:episode|ep\.?)\s*(\d{1,3})"#
    private static let episodeOnly = #"(?i)\b(?:episode|ep\.?)\s*(\d{1,3})\b"#
    private static let yearPattern = #"\b(19[5-9]\d|20[0-4]\d)\b"#
    private static let imdbPattern = #"\b(tt\d{7,9})\b"#

    private static let noise: [String] = [
        "watch online free", "watch online", "free online", "full movie", "full episodes",
        "streaming", "hd", "4k", "1080p", "720p", "subbed", "dubbed", "english sub",
        "english subs", "online free", "putlocker", "download", "movies", "tv series",
        "series online", "free movies", "movie", "tv show", "tv"
    ]

    /// Parses a page title with a fallback (usually the page URL, or a second
    /// title such as og:title).
    public static func parse(raw: String, fallback: String) -> ParsedTitle {
        let rawTitle = raw
        let path = lastPathSegment(fallback)
        let best = firstNonEmpty(rawTitle, path, fallback)

        var result = ParsedTitle(title: "")
        result.imdb = firstMatch(imdbPattern, in: fallback + " " + rawTitle)?.first ?? ""

        // Season / episode: S01E02, then 1x02, then "Season 1 Episode 2", then
        // a bare "Episode 5". Each form is tried on the title before the URL.
        if let groups = firstMatch(sE, in: best) ?? firstMatch(sE, in: fallback) {
            result.season = clamp(groups, 1, 1, 99)
            result.episode = clamp(groups, 2, 1, 999)
        } else if let groups = firstMatch(nxNN, in: best) ?? firstMatch(nxNN, in: fallback) {
            result.season = clamp(groups, 1, 1, 99)
            result.episode = clamp(groups, 2, 1, 999)
        } else if let groups = firstMatch(wordSeason, in: best) {
            result.season = clamp(groups, 1, 1, 99)
            result.episode = clamp(groups, 2, 1, 999)
        } else if let groups = firstMatch(episodeOnly, in: best) {
            result.episode = clamp(groups, 1, 1, 999)
        }

        if let year = firstMatch(yearPattern, in: best)?.first {
            result.year = year
        } else if let year = firstMatch(yearPattern, in: fallback)?.first {
            result.year = year
        }

        result.title = cleanTitle(best)
        if result.title.isEmpty { result.title = cleanTitle(rawTitle) }
        return result
    }

    // MARK: - Cleaning

    /// Removes years, season/episode markers, site suffixes, noise words and
    /// separators, leaving a title fit for a search field.
    static func cleanTitle(_ input: String?) -> String {
        guard let input else { return "" }
        var s = input

        s = replace(#"\(\s*(19|20)\d{2}\s*\)"#, in: s, with: " ")
        s = replace(#"(?i)\bs\d{1,2}[\s._:-]*e\d{1,3}\b"#, in: s, with: " ")
        s = replace(#"(?i)\b\d{1,2}x\d{2,3}\b"#, in: s, with: " ")
        s = replace(#"(?i)season\s*\d+.*$"#, in: s, with: " ")
        s = replace(#"(?i)\bepisode\s*\d+\b"#, in: s, with: " ")

        // Aggregator suffixes: " | SiteName" / " - SiteName HD" / " • Site".
        if let cut = s.firstIndex(where: { "|•·".contains($0) }) {
            s = String(s[..<cut])
        }
        s = replace(#"\s+[-–—]\s+[^-–—]{2,28}$"#, in: s, with: " ")

        s = replace(#"[\._]+"#, in: s, with: " ")
        s = replace(#"(?i)\b(watch|stream|online|free|full|hd|4k|1080p|720p)\b"#, in: s, with: " ")
        for word in noise {
            s = replace("(?i)\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b", in: s, with: " ")
        }

        s = replace(#"\s{2,}"#, in: s, with: " ")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        s = replace(#"^[\s&\-–—:.,/]+"#, in: s, with: "")
        s = replace(#"[\s&\-–—:.,/]+$"#, in: s, with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "" when the text is only the site's name: the tail of "FROM S1:E1 - Cinejoy".
    static func notSite(_ text: String?, domTitle: String?) -> String? {
        guard let text, let domTitle, !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            return text
        }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let tailPattern = #"(?is).+\s[-–—|•·]\s*"# + NSRegularExpression.escapedPattern(for: trimmed) + #"\s*"#
        if domTitle.range(of: tailPattern, options: .regularExpression) != nil { return "" }

        let sitePattern = #"(?s).+\s[-–—|•·]\s*([^-–—|•·]{2,30})\s*$"#
        guard let match = firstMatch(sitePattern, in: domTitle), match.count > 1 else { return text }
        let site = match[1].trimmingCharacters(in: .whitespaces).lowercased()
        if !site.isEmpty, trimmed.lowercased().hasPrefix(site) { return "" }
        return text
    }

    // MARK: - Small helpers

    private static func firstNonEmpty(_ values: String?...) -> String {
        for value in values {
            if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return ""
    }

    /// Last path part of a URL, query and fragment dropped, hyphens turned
    /// into spaces. A string that is not a URL comes back nearly as it was.
    static func lastPathSegment(_ url: String?) -> String {
        guard let url else { return "" }
        var u = replace(#"[?#].*$"#, in: url, with: "")
        if u.hasSuffix("?") || u.hasSuffix("#") {
            u.removeLast()
        }
        let parts = u.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for part in parts.reversed() where !part.trimmingCharacters(in: .whitespaces).isEmpty {
            return part.replacingOccurrences(of: "-", with: " ")
        }
        return ""
    }

    /// NSRegularExpression wrapper that returns the full match followed by the
    /// capture groups, or nil when nothing matched.
    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let full = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: full) else { return nil }
        var groups: [String] = []
        for index in 0..<match.numberOfRanges {
            guard let range = Range(match.range(at: index), in: text) else {
                groups.append("")
                continue
            }
            groups.append(String(text[range]))
        }
        return groups
    }

    private static func replace(_ pattern: String, in text: String, with replacement: String) -> String {
        text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }

    private static func clamp(_ groups: [String], _ index: Int, _ low: Int, _ high: Int) -> Int {
        guard index < groups.count, let value = Int(groups[index]) else { return 0 }
        return max(low, min(high, value))
    }
}
