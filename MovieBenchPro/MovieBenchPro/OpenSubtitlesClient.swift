import Foundation

// One Danish subtitle result from the OpenSubtitles REST API v1.
// The fileId is needed for the download step; it is never shown in the UI.
struct SubtitleSearchResult: Identifiable, Equatable {
    let id: Int
    let fileId: Int
    let fileName: String
    let language: String
    let release: String
    let format: String
    let downloadCount: Int
}

// Client for the official OpenSubtitles REST API v1.
// Uses only the API key the user entered in Settings (Keychain).
// There is no hardcoded key and no fallback key.
enum OpenSubtitlesClient {
    static let userAgent = "MovieBenchPro-iOS v1.0"

    private static let searchEndpoint = "https://api.opensubtitles.com/api/v1/subtitles"
    private static let downloadEndpoint = "https://api.opensubtitles.com/api/v1/download"

    static var hasApiKey: Bool {
        KeychainHelper.hasKey
    }

    // Search Danish subtitles by title. No key in Keychain throws the
    // clear Danish settings message; every other failure is the shared
    // subtitleSearchFailed message from section 5.
    static func searchDanishSubtitles(query: String) async throws -> [SubtitleSearchResult] {
        guard let apiKey = KeychainHelper.readKey(), !apiKey.isEmpty else {
            throw SubtitleSearchError.missingKey
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SubtitleSearchError.searchFailed
        }

        var components = URLComponents(string: searchEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "query", value: trimmed),
            URLQueryItem(name: "languages", value: "da")
        ]
        guard let url = components?.url else {
            throw SubtitleSearchError.searchFailed
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(apiKey, forHTTPHeaderField: "Api-Key")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        do {
            let (responseData, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw SubtitleSearchError.searchFailed
            }
            data = responseData
        } catch let error as SubtitleSearchError {
            throw error
        } catch {
            throw SubtitleSearchError.searchFailed
        }

        let decoded: SearchResponse
        do {
            decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        } catch {
            throw SubtitleSearchError.searchFailed
        }
        return decoded.data.map { $0.toResult() }
    }

    // Download the subtitle file for one result: POST /download returns
    // a temporary link, which is then fetched and parsed with the shared
    // parser, so encoding (UTF-8/UTF-16/Windows-1252) works as for a
    // locally imported file.
    static func downloadAndParse(result: SubtitleSearchResult) async throws -> [SubtitleCue] {
        guard let apiKey = KeychainHelper.readKey(), !apiKey.isEmpty else {
            throw SubtitleSearchError.missingKey
        }
        let link = try await requestDownloadLink(fileId: result.fileId, apiKey: apiKey)
        let data = try await fetchSubtitleData(link: link, apiKey: apiKey)
        do {
            return try SubtitleParser.parse(data: data)
        } catch let error as SubtitleParseError {
            throw SubtitleSearchError.parseFailed(AppPlaybackError.fromSubtitleParseError(error))
        } catch {
            throw SubtitleSearchError.searchFailed
        }
    }

    private static func requestDownloadLink(fileId: Int, apiKey: String) async throws -> URL {
        guard let url = URL(string: downloadEndpoint) else {
            throw SubtitleSearchError.searchFailed
        }
        let body = DownloadRequest(file_id: fileId, sub_format: "srt", nowPlaying: false)
        let bodyData: Data
        do {
            bodyData = try JSONEncoder().encode(body)
        } catch {
            throw SubtitleSearchError.searchFailed
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "Api-Key")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw SubtitleSearchError.searchFailed
            }
            let decoded = try JSONDecoder().decode(DownloadResponse.self, from: data)
            guard let link = URL(string: decoded.link) else {
                throw SubtitleSearchError.searchFailed
            }
            return link
        } catch let error as SubtitleSearchError {
            throw error
        } catch {
            throw SubtitleSearchError.searchFailed
        }
    }

    private static func fetchSubtitleData(link: URL, apiKey: String) async throws -> Data {
        // The download link is a temporary CDN URL. Never send the user's
        // API key to it (it would leak if the link pointed elsewhere),
        // and refuse non-HTTPS links outright.
        guard link.scheme?.lowercased() == "https" else {
            throw SubtitleSearchError.searchFailed
        }
        var request = URLRequest(url: link)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw SubtitleSearchError.searchFailed
            }
            return data
        } catch let error as SubtitleSearchError {
            throw error
        } catch {
            throw SubtitleSearchError.searchFailed
        }
    }

    // MARK: - Errors

    enum SubtitleSearchError: Error, Equatable {
        case missingKey
        case searchFailed
        case parseFailed(AppPlaybackError)

        var message: String {
            switch self {
            case .missingKey:
                return "Du skal først indtaste din egen OpenSubtitles-nøgle i Indstillinger."
            case .searchFailed:
                return AppPlaybackError.subtitleSearchFailed.message
            case .parseFailed(let appError):
                return appError.message
            }
        }
    }

    // MARK: - Wire models (private, never logged)

    private struct SearchResponse: Decodable {
        let total_count: Int?
        let data: [SearchItem]
    }

    private struct SearchItem: Decodable {
        let id: Int
        let type: String?
        let attributes: Attributes

        // The API returns id as a String ("12345") most of the time,
        // occasionally as a number. Accept both.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let rawId: String?
            if let stringId = try? container.decode(String.self, forKey: .id) {
                rawId = stringId
            } else if let intId = try? container.decode(Int.self, forKey: .id) {
                rawId = String(intId)
            } else {
                rawId = nil
            }
            guard let idValue = rawId, let parsed = Int(idValue) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .id,
                    in: container,
                    debugDescription: "OpenSubtitles id er hverken String eller Int"
                )
            }
            self.id = parsed
            self.type = try container.decodeIfPresent(String.self, forKey: .type)
            self.attributes = try container.decode(Attributes.self, forKey: .attributes)
        }

        enum CodingKeys: String, CodingKey {
            case id
            case type
            case attributes
        }

        func toResult() -> SubtitleSearchResult {
            let file = attributes.files.first
            return SubtitleSearchResult(
                id: id,
                fileId: file?.file_id ?? 0,
                fileName: file?.file_name ?? attributes.release ?? "",
                language: attributes.language ?? "",
                release: attributes.release ?? "",
                format: file?.format ?? "",
                downloadCount: attributes.downloads ?? 0
            )
        }
    }

    private struct Attributes: Decodable {
        let language: String?
        let downloads: Int?
        let files: [FileInfo]
        let release: String?

        struct FileInfo: Decodable {
            let file_id: Int
            let file_name: String?
            let format: String?
        }
    }

    private struct DownloadRequest: Encodable {
        let file_id: Int
        let sub_format: String
        let nowPlaying: Bool
    }

    private struct DownloadResponse: Decodable {
        let link: String
    }
}
