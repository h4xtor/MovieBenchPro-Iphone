import Foundation

// Pulls title / year / season / episode / imdb id out of whatever the page
// gives us. Heuristic by necessity: aggregator DOM titles are garbage soup,
// so every signal is optional. Port of TitleParser.java.
struct TitleParser {
    var title: String = ""
    var year: String = ""
    var season: Int = 0
    var episode: Int = 0
    var imdb: String = ""
    var raw: String = ""

    private static let regexSE = try! NSRegularExpression(pattern: "(?i)\\bs(\\d{1,2})[\\s._:-]*e(\\d{1,3})\\b")
    private static let regexNxNn = try! NSRegularExpression(pattern: "(?i)\\b(\\d{1,2})x(\\d{2,3})\\b")
    private static let regexWord = try! NSRegularExpression(pattern: "(?i)season\\s*(\\d{1,2})\\s*(?:episode|ep\\.?)\\s*(\\d{1,3})")
    private static let regexEpisodeOnly = try! NSRegularExpression(pattern: "(?i)\\b(?:episode|ep\\.?)\\s*(\\d{1,3})\\b")
    private static let regexYear = try! NSRegularExpression(pattern: "\\b(19[5-9]\\d|20[0-4]\\d)\\b")
    private static let regexImdb = try! NSRegularExpression(pattern: "\\b(tt\\d{7,9})\\b")

    private static let noiseWords = [
        "watch online free", "watch online", "free online", "full movie", "full episodes",
        "streaming", "hd", "4k", "1080p", "720p", "subbed", "dubbed", "english sub",
        "english subs", "online free", "putlocker", "download", "movies", "tv series",
        "series online", "free movies", "movie", "tv show", "tv",
    ]

    static func parse(domTitle: String?, url: String?, ogTitle: String?, h1: String?) -> TitleParser {
        var parser = TitleParser()
        parser.raw = domTitle ?? ""

        let best = firstNonEmpty(
            notSite(ogTitle, domTitle: domTitle),
            notSite(h1, domTitle: domTitle),
            domTitle,
            lastPathSegment(url)
        )

        if let match = firstMatch(regexSE, in: best) ?? firstMatch(regexSE, in: url) {
            parser.season = clampInt(match.1, 1, 99)
            parser.episode = clampInt(match.2, 1, 999)
        } else if let match = firstMatch(regexNxNn, in: best) ?? firstMatch(regexNxNn, in: url) {
            parser.season = clampInt(match.1, 1, 99)
            parser.episode = clampInt(match.2, 1, 999)
        } else if let match = firstMatch(regexWord, in: best) {
            parser.season = clampInt(match.1, 1, 99)
            parser.episode = clampInt(match.2, 1, 999)
        } else if let match = firstMatch(regexEpisodeOnly, in: best) {
            parser.episode = clampInt(match.1, 1, 999)
        }

        let imdbHaystack = (url ?? "") + " " + (domTitle ?? "")
        if let match = firstMatch(regexImdb, in: imdbHaystack) {
            parser.imdb = match.1
        }

        if let match = firstMatch(regexYear, in: best) {
            parser.year = match.1
        }

        parser.title = cleanTitle(best)
        if parser.title.isEmpty {
            parser.title = cleanTitle(domTitle)
        }
        return parser
    }

    private static func firstMatch(_ regex: NSRegularExpression, in text: String?) -> (String, String)? {
        guard let text, !text.isEmpty else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.range(at: 1).location != NSNotFound,
              let first = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let firstGroup = String(text[first])
        if match.numberOfRanges > 2,
           match.range(at: 2).location != NSNotFound,
           let second = Range(match.range(at: 2), in: text) {
            return (firstGroup, String(text[second]))
        }
        return (firstGroup, "")
    }

    private static func cleanTitle(_ input: String?) -> String {
        guard let input, !input.isEmpty else { return "" }
        var s = input
        s = replacing(s, pattern: "\\(\\s*(19|20)\\d{2}\\s*\\)", with: " ")
        s = replacing(s, pattern: "(?i)\\bs\\d{1,2}[\\s._:-]*e\\d{1,3}\\b", with: " ")
        s = replacing(s, pattern: "(?i)\\b\\d{1,2}x\\d{2,3}\\b", with: " ")
        s = replacing(s, pattern: "(?i)season\\s*\\d+.*$", with: " ")
        s = replacing(s, pattern: "(?i)\\bepisode\\s*\\d+\\b", with: " ")
        // aggregator suffixes: " | SiteName" / " - SiteName HD" / " • Site"
        if let cut = s.firstIndex(where: { $0 == "|" || $0 == "•" || $0 == "·" }) {
            s = String(s[..<cut])
        }
        s = replacing(s, pattern: "\\s+[-–—]\\s+[^-–—]{2,28}$", with: " ")
        s = replacing(s, pattern: "[\\._]+", with: " ")
        s = replacing(s, pattern: "(?i)\\b(watch|stream|online|free|full|hd|4k|1080p|720p)\\b", with: " ")
        for n in noiseWords {
            s = replacing(s, pattern: "(?i)\\b" + NSRegularExpression.escapedPattern(for: n) + "\\b", with: " ")
        }
        s = replacing(s, pattern: "\\s{2,}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        s = replacing(s, pattern: "^[\\s&\\-–—:.,/]+", with: "")
        s = replacing(s, pattern: "[\\s&\\-–—:.,/]+$", with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replacing(_ input: String, pattern: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(
            in: input,
            range: range,
            withTemplate: replacement.replacingOccurrences(of: "\\", with: "\\\\")
        )
    }

    /// "" when the text is only the site's name: the tail of "FROM S1:E1 - Cinejoy".
    private static func notSite(_ text: String?, domTitle: String?) -> String {
        guard let text, let domTitle, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return text ?? ""
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let tailPattern = ".*[\\s\\-–—|•·]\\s*" + NSRegularExpression.escapedPattern(for: trimmed) + "\\s*"
        if let regex = try? NSRegularExpression(pattern: tailPattern, options: [.dotMatchesLineSeparators]),
           let match = regex.firstMatch(
               in: domTitle,
               range: NSRange(domTitle.startIndex..<domTitle.endIndex, in: domTitle)
           ),
           match.range.location != NSNotFound {
            return ""
        }
        // The site's slogan as og:title, "7Movies · Watch Movies…", headed by the title's site tail.
        if let tailRegex = try? NSRegularExpression(pattern: ".*[\\s\\-–—|•·]\\s*([^\\-–—|•·]{2,30})\\s*$", options: [.dotMatchesLineSeparators]),
           let match = tailRegex.firstMatch(
               in: domTitle,
               range: NSRange(domTitle.startIndex..<domTitle.endIndex, in: domTitle)
           ),
           match.numberOfRanges > 1,
           let groupRange = Range(match.range(at: 1), in: domTitle) {
            let site = String(domTitle[groupRange])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if trimmed.lowercased().hasPrefix(site) {
                return ""
            }
        }
        return text
    }

    private static func firstNonEmpty(_ values: String?...) -> String {
        for value in values {
            if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return ""
    }

    private static func lastPathSegment(_ url: String?) -> String {
        guard let url, !url.isEmpty else { return "" }
        let stripped = url.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? url
        let parts = stripped.split(separator: "/", omittingEmptySubsequences: false)
        for part in parts.reversed() where !part.trimmingCharacters(in: .whitespaces).isEmpty {
            return String(part).replacingOccurrences(of: "-", with: " ")
        }
        return ""
    }

    private static func clampInt(_ s: String, _ lo: Int, _ hi: Int) -> Int {
        let value = Int(s) ?? 0
        return max(lo, min(hi, value))
    }

    /// Human label used in dialogs and cast metadata.
    func label() -> String {
        var text = title.isEmpty ? "Ukendt titel" : title
        if season > 0 && episode > 0 {
            text += String(format: " S%02dE%02d", season, episode)
        } else if !year.isEmpty {
            text += " (\(year))"
        }
        return text
    }

    /// Series get season/episode searches; films get year/movie searches.
    var isSeries: Bool {
        season > 0 || episode > 0
    }

    /// False for homepages and section titles: those must go through manual search.
    var sane: Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count < 2 || t.count > 90 { return false }
        let lower = t.lowercased()
        if lower == "shows" || lower == "movies" || lower == "home" || lower == "tv" { return false }
        if lower.contains("movies") && lower.contains("shows") { return false }
        return t.range(of: "[a-zA-Z]", options: .regularExpression) != nil
    }

    /// Ordered candidate titles for provider search when the cleaned one misses.
    func candidates() -> [String] {
        var out: [String] = []
        if !title.isEmpty {
            out.append(title)
        }
        let rawClean = Self.cleanTitle(raw)
        if !rawClean.isEmpty && !out.contains(rawClean) {
            out.append(rawClean)
        }
        return out
    }
}
