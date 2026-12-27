import Foundation

// Error codes and Danish messages from section 5 of docs/ARKITEKTUR.md.
// Cast errors arrive already translated through CastState.error(String);
// the cast cases below are kept here so every screen uses one table.
enum AppPlaybackError: Error, Equatable {
    case unsupportedFormat
    case fileUnreadable
    case networkFailed
    case httpError
    case subtitleUnreadable
    case subtitleEmpty
    case castNotFound
    case castFailed
    case castLost
    case castNoSubtitle
    case localServerFailed
    case subtitleSearchFailed
    case speechNotFound
    case translationUnsupported
    case subtitlesNeedFile
    case subtitleMakingFailed
    case noWiFi
    case diskFull

    var message: String {
        switch self {
        case .unsupportedFormat:
            return "Formatet kan ikke afspilles. Prøv en MP4-, MOV- eller HLS-fil."
        case .fileUnreadable:
            return "Filen kunne ikke åbnes. Kontrollér, at den stadig findes."
        case .networkFailed:
            return "Kunne ikke hente videoen. Kontrollér dit netværk."
        case .httpError:
            return "Serveren svarede med en fejl. Linket virker ikke."
        case .subtitleUnreadable:
            return "Tekstfilen kunne ikke læses. Prøv en anden fil."
        case .subtitleEmpty:
            return "Der var ingen tekstlinjer i filen."
        case .castNotFound:
            return "Der blev ikke fundet nogen TV på netværket."
        case .castFailed:
            return "Kunne ikke forbinde til TV'et efter tre forsøg."
        case .castLost:
            return "Forbindelsen til TV'et blev afbrudt."
        case .castNoSubtitle:
            return "TV'et kunne ikke vise tekstsporet."
        case .localServerFailed:
            return "Kunne ikke dele filen med TV'et."
        case .subtitleSearchFailed:
            return "Søgningen gav intet. Kontrollér din nøgle og dit netværk."
        case .speechNotFound:
            return "Der blev ikke fundet tale i filmen."
        case .translationUnsupported:
            return "Telefonen kan ikke oversætte til dansk."
        case .subtitlesNeedFile:
            return "Det virker kun med MP4- og MOV-film, ikke med HLS-links."
        case .subtitleMakingFailed:
            return "Det lykkedes ikke. Hold appen åben, og prøv igen."
        case .noWiFi:
            return "Telefonen er ikke på Wi-Fi. Slå det til, og prøv igen."
        case .diskFull:
            return "Der er ikke plads nok på telefonen."
        }
    }

    static func fromSubtitleParseError(_ error: SubtitleParseError) -> AppPlaybackError {
        switch error {
        case .empty:
            return .subtitleEmpty
        case .unreadable:
            return .subtitleUnreadable
        case .noCues:
            return .subtitleEmpty
        }
    }

    // Extensions the local AVPlayer accepts: MP4, MOV and HLS playlists.
    static let supportedExtensions: Set<String> = ["mp4", "mov", "m3u8", "m4v"]

    // Extensions the Cast receiver can play directly from a captured stream
    // URL. Matches CastController.mediaContentType(for:) plus the DASH
    // override the web player sends: the TV handles MKV and WebM, which
    // the local AVPlayer cannot open.
    static let castSupportedExtensions: Set<String> = ["mp4", "m4v", "mov", "m3u8", "mpd", "mkv", "webm"]

    static func hasUnsupportedExtension(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext.isEmpty {
            return false
        }
        return !supportedExtensions.contains(ext)
    }

    // One shared format check for streams captured by the web player, so
    // "Afspil i app" and "Cast" are only offered for formats the chosen
    // destination actually accepts (PlayerController.load and
    // CastController.loadStream respectively). URLs without an extension
    // (HLS/DASH decided by Content-Type) are allowed through.

    /// True when the local player (AVPlayer) can open the captured stream.
    static func isLocallyPlayable(_ url: URL) -> Bool {
        !hasUnsupportedExtension(url)
    }

    /// True when the Cast receiver can play the captured stream directly.
    static func isCastable(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext.isEmpty {
            return true
        }
        return castSupportedExtensions.contains(ext)
    }
}
