import Foundation

// Error codes and Danish messages from section 5 of docs/ARKITEKTUR.md.
// Cast errors arrive already translated through CastState.error(String);
// the cast cases below are kept here so every screen uses one table.
enum AppPlaybackError: Equatable {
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

    // Extensions the player accepts: MP4, MOV and HLS playlists.
    static let supportedExtensions: Set<String> = ["mp4", "mov", "m3u8", "m4v"]

    static func hasUnsupportedExtension(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext.isEmpty {
            return false
        }
        return !supportedExtensions.contains(ext)
    }
}
