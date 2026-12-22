import Foundation

/// Stream-versus-ad URL classification, ported from the Android app's
/// `StreamFilter.java` with the same method names.
///
/// The rules are pure string checks; the only shared state is the `typed`
/// table, which is guarded by a lock so the web bridge can call these from
/// its own thread while the player reads them.
public enum StreamFilter {

    /// Addresses the page's own requests showed to be media by Content-Type.
    /// `true` marks an HLS/DASH manifest, `false` a plain media file.
    private static let lock = NSLock()
    private static var typedTable: [String: Bool] = [:]

    /// Java clears the map once it grows past 200 entries.
    private static let typedLimit = 200

    // MARK: - Content-Type memory

    /// Remembers a media address that has no telling name (e.g. `/play/token`).
    /// A playlist answer wins: once typed as a playlist the entry stays `true`.
    public static func typed(_ url: String?, contentType: String?) {
        guard let url else { return }
        let lowered = contentType?.lowercased() ?? ""
        let isPlaylist = lowered.contains("mpegurl") || lowered.contains("dash+xml")

        lock.lock()
        defer { lock.unlock() }
        if typedTable.count > typedLimit { typedTable.removeAll(keepingCapacity: true) }
        typedTable[url] = (typedTable[url] ?? false) || isPlaylist
    }

    public static func isTyped(_ url: String?) -> Bool {
        guard let url else { return false }
        lock.lock()
        defer { lock.unlock() }
        return typedTable[url] != nil
    }

    /// Known by its Content-Type to be an HLS or DASH manifest.
    public static func isTypedPlaylist(_ url: String?) -> Bool {
        guard let url else { return false }
        lock.lock()
        defer { lock.unlock() }
        return typedTable[url] == true
    }

    // MARK: - Streams

    /// True for media a player actually asks for: playlists, manifests and
    /// plain files. A URL remembered by `typed` is always a stream.
    public static func isStream(_ url: String?) -> Bool {
        guard let url else { return false }
        if isTyped(url) { return true }

        let s = url.lowercased()
        if s.hasPrefix("blob:") || s.hasPrefix("data:") || s.hasPrefix("about:") { return false }
        return s.contains(".m3u8") || s.contains(".mpd") || s.contains(".mp4")
            || s.contains(".mkv") || s.contains(".webm")
            || s.contains("format=m3u8") || s.contains("/manifest")
            || isInitSegment(url) || isOldFile(url)
    }

    /// Containers only the phone can open; the cast re-encodes them.
    /// Deliberately not `.avif` pictures, which end in `.avi`-like letters but
    /// have their own extension.
    public static func isOldFile(_ url: String?) -> Bool {
        guard let url else { return false }
        let s = url.lowercased()
        return s.range(of: #"\.(avi|flv|mov|m4v)($|\?)"#, options: .regularExpression) != nil
    }

    /// fMP4 init segment (`init-stream0.m4s`, `init-v1.mp4`): only headers, no
    /// film on its own.
    public static func isInitSegment(_ url: String?) -> Bool {
        let s = safe(url).lowercased()
        let name = s.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? s
        return name.hasPrefix("init") && (name.contains(".m4s") || name.contains(".mp4"))
    }

    /// Playlist names to try next to an init segment, most common first.
    public static func siblingPlaylists(_ url: String) -> [String] {
        let s = safe(url)
        let dir: String
        if let slash = s.lastIndex(of: "/") {
            dir = String(s[...slash])
        } else {
            dir = ""
        }
        return [dir + "master.m3u8", dir + "index.m3u8", dir + "playlist.m3u8"]
    }

    // MARK: - Captured media and subtitles

    /// Everything worth remembering for the bridge: the stream itself plus the
    /// subtitle files the page may hand us. A `.vtt` is never cast, but the
    /// bridge needs it when it exists.
    public static func isCaptured(_ url: String?) -> Bool {
        if isStream(url) { return true }
        guard let url else { return false }
        let s = url.lowercased()
        if s.hasPrefix("blob:") || s.hasPrefix("data:") || s.hasPrefix("about:") { return false }
        return s.contains(".vtt") || s.contains(".srt")
    }

    // MARK: - Ads

    /// Ad and tracking hosts. Skipped entirely: never captured, never
    /// reported, never cast.
    public static func isAd(_ url: String?) -> Bool {
        guard let url else { return false }
        let u = url.lowercased()
        for host in adHosts where u.contains(host) { return true }
        return u.contains("/ads/") || u.contains("/adserver/") || u.contains("/popunder")
    }

    /// The host list from the Android app, unchanged.
    private static let adHosts: [String] = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google",
        "adsystem.com", "amazon-adsystem", "popads.net", "popcash.net", "propellerads.com",
        "exoclick.com", "exosrv.com", "juicyads.com", "trafficjunky.net", "trafficfactory",
        "hilltopads.net", "adsterra.com", "onclckds.com", "clickadu.com", "mgid.com",
        "revcontent.com", "zergnet.com", "adnxs.com", "openx.net", "pubmatic.com",
        "criteo.com", "taboola.com", "outbrain.com", "adcash.com", "tsyndicate.com",
        "pemsrv.com", "dtscout.com", "realsrv.com", "juicyads", "adnium.com",
        "adpushup.com", "adroll.com", "adsafeprotected.com", "bidswitch.net", "casalemedia.com",
        "contextweb.com", "crwdcntrl.net", "demdex.net", "dotomi.com", "emxdgt.com",
        "exelator.com", "eyeota.net", "gumgum.com", "indexww.com", "inmobi.com",
        "krxd.net", "lijit.com", "mathtag.com", "moatads.com", "nativo.com",
        "netmng.com", "3lift.com", "sharethrough.com", "smaato.net", "smartadserver.com",
        "spotxchange.com", "tapad.com", "teads.tv", "tremorhub.com", "triplelift.com",
        "turn.com", "undertone.com", "vidoomy.com", "yieldmo.com", "zemanta.com",
        "adform.net", "adition.com", "adocean.pl", "adotmob.com", "adskeeper.com",
        "betweendigital.com", "bttrack.com", "clickagy.com", "cootlogix.com", "exdynsrv.com",
        "exo2019.com", "hardsextube", "jads.co", "javbucks", "juicyads2.com",
        "linkbucks", "loomou.com", "madadsmedia.com", "nster.net", "pemsrv2.com",
        "popmyads.com", "popwin.net", "revenuehits.com", "srv-ad.com", "syndicationex.com",
        "topadvert.ru", "traffic-media.co", "trafficstars.com", "tsyndicate.net", "unlimads.com",
        "xlivrdr.com", "zaparena.site", "zergnet", "zonatrafego"
    ]

    // MARK: - Safe form for logs

    /// Host and path only, never the query. Stream URLs carry expiring tokens,
    /// so this is the only form allowed in a log line or a toast.
    public static func safe(_ url: String?) -> String {
        guard var value = url else { return "" }
        if let cut = value.firstIndex(of: "?") { value = String(value[..<cut]) }
        if let cut = value.firstIndex(of: "#") { value = String(value[..<cut]) }
        return value
    }
}
