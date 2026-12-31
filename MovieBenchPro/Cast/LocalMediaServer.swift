#if canImport(GoogleCast)
// LocalMediaServer.swift
// Minimal HTTP server (Network.framework only) that hands exactly one local
// media file plus its WebVTT subtitle track to the TV receiver. The listener
// binds all interfaces (loopback included) on a random free port so the TV on
// the LAN can reach it; every path other than the two published ones is a
// 404, and there is no directory listing. HTTP Range support is mandatory:
// the Cast receiver cannot seek without 206 responses. See ARKITEKTUR afsnit 9.

import Foundation
import Network
#if canImport(Darwin)
import Darwin
#endif

final class LocalMediaServer {

    // MARK: - Range logic (pure, testable without any network)

    /// The outcome of resolving a Range header against a file size.
    struct ResolvedRange: Equatable {
        var start: Int64          // first byte served (inclusive)
        var end: Int64            // last byte served (inclusive); < start means empty body
        var isPartial: Bool       // true when a 206 response is required
        var isUnsatisfiable: Bool // true when a 416 response is required

        var contentLength: Int64 { isUnsatisfiable ? 0 : max(0, end - start + 1) }
    }

    /// Resolves an HTTP `Range` header value against `totalSize`.
    ///
    /// Supported forms (single range only, which is all the Cast receiver sends):
    /// `bytes=a-b`, `bytes=a-`, `bytes=-n` (last n bytes). An end beyond the
    /// file is clamped to the last byte. A start at or past the end of the file
    /// is unsatisfiable (416). A missing or syntactically malformed header is
    /// ignored and the full body is served (allowed by RFC 7233 section 3.1).
    static func resolveRange(headerValue: String?, totalSize: Int64) -> ResolvedRange {
        let total = max(0, totalSize)
        let full = ResolvedRange(start: 0, end: total - 1, isPartial: false, isUnsatisfiable: false)
        let unsatisfiable = ResolvedRange(start: 0, end: -1, isPartial: false, isUnsatisfiable: true)

        guard total > 0 else { return full }
        guard let raw = headerValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return full }

        let lower = raw.lowercased()
        guard lower.hasPrefix("bytes=") else { return full }

        // Only the first range of a multi-range header is honoured.
        let spec = String(lower.dropFirst("bytes=".count))
            .split(separator: ",")
            .first?
            .trimmingCharacters(in: .whitespaces)
        guard let spec, spec.contains("-") else { return full }

        let parts = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return full }
        let first = parts[0].trimmingCharacters(in: .whitespaces)
        let second = parts[1].trimmingCharacters(in: .whitespaces)

        if first.isEmpty {
            // Suffix form: bytes=-n serves the last n bytes.
            guard let suffix = Int64(second), suffix > 0 else { return full }
            let start = max(0, total - suffix)
            return ResolvedRange(start: start, end: total - 1, isPartial: true, isUnsatisfiable: false)
        }

        guard let start = Int64(first), start >= 0 else { return full }
        if start >= total { return unsatisfiable }

        if second.isEmpty {
            // Open-ended form: bytes=a- serves from a to the end of the file.
            return ResolvedRange(start: start, end: total - 1, isPartial: true, isUnsatisfiable: false)
        }

        guard let requestedEnd = Int64(second) else { return full }
        if requestedEnd < start { return unsatisfiable }
        return ResolvedRange(
            start: start,
            end: min(requestedEnd, total - 1),
            isPartial: true,
            isUnsatisfiable: false
        )
    }

    /// MIME type for a media file extension (without the leading dot).
    static func mediaContentType(forPathExtension ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "m3u8": return "application/vnd.apple.mpegurl"
        case "webm": return "video/webm"
        case "mkv": return "video/x-matroska"
        case "vtt": return "text/vtt; charset=utf-8"
        default: return "application/octet-stream"
        }
    }

    /// The first usable IPv4 address of this device (Wi-Fi preferred), or
    /// loopback when no LAN interface is up.
    static func localIPv4Address() -> String {
#if canImport(Darwin)
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return "127.0.0.1" }
        defer { freeifaddrs(interfaces) }

        var fallback: String?
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let entry = current.pointee
            cursor = entry.ifa_next
            guard let name = entry.ifa_name,
                  let address = entry.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let interfaceName = String(cString: name)
            let sockaddr = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee
            var addr = sockaddr.sin_addr
            var buffer = [CChar](repeating: 0, count: 48)
            guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let ip = String(cString: buffer)
            if ip.hasPrefix("127.") { continue }
            // Link-local APIPA addresses are not routable from a Chromecast on
            // Wi-Fi; never hand one to the receiver as the media host.
            if ip.hasPrefix("169.254.") { continue }
            if interfaceName == "en0" { return ip }
            if fallback == nil { fallback = ip }
        }
        return fallback ?? "127.0.0.1"
#else
        return "127.0.0.1"
#endif
    }

    // MARK: - Server state

    private let fileURL: URL?
    private var subtitleData: Data?
    /// Random per-server token embedded in both published paths. A new server
    /// instance is created for every cast session, so the token rotates with
    /// each session and other devices on the same Wi-Fi cannot guess the URL.
    let pathToken = UUID().uuidString.lowercased()
    private let queue = DispatchQueue(label: "cast.local-media-server", qos: .utility)

    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var isAccessingScopedResource = false
    private var isStopped = true
    private var didReportStart = false

    /// The bound port. Valid after a successful `start`.
    private(set) var port: NWEndpoint.Port?

    init(fileURL: URL?, subtitleData: Data?) {
        self.fileURL = fileURL
        self.subtitleData = subtitleData
    }

    /// The path the media file is served under, prefixed with the random token.
    var mediaPath: String {
        let ext = fileURL?.pathExtension.lowercased() ?? ""
        return ext.isEmpty ? "/\(pathToken)/media" : "/\(pathToken)/media.\(ext)"
    }

    /// The path the WebVTT track is served under, with the same token prefix.
    var subtitlePath: String { "/\(pathToken)/subs.vtt" }

    var mediaContentType: String {
        Self.mediaContentType(forPathExtension: fileURL?.pathExtension ?? "")
    }

    /// URL handed to the TV for the media file. Nil when no port is bound
    /// yet or when this server only carries subtitles for a remote video.
    var mediaURL: URL? {
        guard fileURL != nil, let port else { return nil }
        return URL(string: "http://\(Self.localIPv4Address()):\(port.rawValue)\(mediaPath)")
    }

    /// URL handed to the TV for the WebVTT track, or nil when there are no cues.
    var subtitleURL: URL? {
        guard subtitleData != nil, let port else { return nil }
        return URL(string: "http://\(Self.localIPv4Address()):\(port.rawValue)\(subtitlePath)")
    }

    /// Starts listening on a random free port.
    func start(completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else {
                completion(.failure(NSError(domain: "LocalMediaServer", code: -1)))
                return
            }
            if listener != nil {
                completion(.success(()))
                return
            }

            // Security-scoped files (from the document picker) must stay open
            // for the whole serving session; balanced in stop().
            if let fileURL {
                isAccessingScopedResource = fileURL.startAccessingSecurityScopedResource()
            }

            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true

            let newListener: NWListener
            do {
                newListener = try NWListener(using: parameters, on: .any)
            } catch {
                endAccess()
                completion(.failure(error))
                return
            }

            isStopped = false
            didReportStart = false
            listener = newListener

            newListener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    port = newListener.port
                    if !didReportStart {
                        didReportStart = true
                        completion(.success(()))
                    }
                case .failed(let error):
                    if !didReportStart {
                        didReportStart = true
                        completion(.failure(error))
                    }
                default:
                    break
                }
            }
            newListener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            newListener.start(queue: queue)
        }
    }

    /// Closes the listener and every open connection. No port stays open
    /// afterwards: cancel() on the listener releases the bound endpoint.
    func stop() {
        queue.sync { [weak self] in
            guard let self else { return }
            isStopped = true
            listener?.cancel()
            listener = nil
            for connection in connections.values {
                connection.cancel()
            }
            connections.removeAll()
            port = nil
            endAccess()
        }
    }

    private func endAccess() {
        if isAccessingScopedResource {
            fileURL?.stopAccessingSecurityScopedResource()
            isAccessingScopedResource = false
        }
    }

    // MARK: - Connection handling

    private func accept(_ connection: NWConnection) {
        let id = UUID()
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .cancelled, .failed:
                self?.connections[id] = nil
                _ = connection
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveRequest(on: connection, id: id)
    }

    private func receiveRequest(on connection: NWConnection, id: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            guard !isStopped, error == nil,
                  let data, !data.isEmpty,
                  let requestText = String(data: data, encoding: .utf8) else {
                if isComplete || error != nil { connection.cancel() }
                return
            }
            handleRequest(requestText, on: connection, id: id)
        }
    }

    private func handleRequest(_ requestText: String, on connection: NWConnection, id: UUID) {
        let lines = requestText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 400 Bad Request")
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 400 Bad Request")
            return
        }
        let method = parts[0].uppercased()
        let rawPath = String(parts[1])
        let path = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawPath

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        // The Cast receiver fetches the WebVTT track from its own origin;
        // preflight OPTIONS + permissive CORS headers on every response are
        // required or the receiver rejects the subtitle track.
        if method == "OPTIONS" {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 204 No Content")
            return
        }

        guard method == "GET" || method == "HEAD" else {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 405 Method Not Allowed")
            return
        }
        let isHead = method == "HEAD"

        if path == mediaPath {
            serveMedia(on: connection, id: id, rangeHeader: headers["range"], isHead: isHead)
        } else if path == subtitlePath {
            serveSubtitles(on: connection, id: id, rangeHeader: headers["range"], isHead: isHead)
        } else {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 404 Not Found")
        }
    }

    private func serveMedia(on connection: NWConnection, id: UUID, rangeHeader: String?, isHead: Bool) {
        guard let fileURL else {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 404 Not Found")
            return
        }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 404 Not Found")
            return
        }
        let size = fileSize(of: fileURL)
        let resolved = Self.resolveRange(headerValue: rangeHeader, totalSize: size)

        if resolved.isUnsatisfiable {
            let header = httpHeader(
                statusLine: "HTTP/1.1 416 Range Not Satisfiable",
                contentType: mediaContentType,
                contentLength: 0,
                contentRange: "bytes */\(size)",
                includeAcceptRanges: true
            )
            send(header, on: connection) { [weak self] in
                self?.close(connection, id: id)
            }
            return
        }

        let contentRange = resolved.isPartial
            ? "bytes \(resolved.start)-\(resolved.end)/\(size)"
            : nil
        let header = httpHeader(
            statusLine: resolved.isPartial ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK",
            contentType: mediaContentType,
            contentLength: resolved.contentLength,
            contentRange: contentRange,
            includeAcceptRanges: true
        )
        send(header, on: connection) { [weak self] in
            guard let self, !isHead, resolved.contentLength > 0 else {
                self?.close(connection, id: id)
                return
            }
            self.sendFileBody(fileURL: fileURL, on: connection, id: id, range: resolved)
        }
    }

    /// Reads the file in 256 KiB chunks; the whole file is never held in memory.
    private func sendFileBody(fileURL: URL, on connection: NWConnection, id: UUID, range: ResolvedRange) {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            close(connection, id: id)
            return
        }
        do {
            try handle.seek(toOffset: UInt64(max(0, range.start)))
        } catch {
            try? handle.close()
            close(connection, id: id)
            return
        }
        var remaining = range.contentLength
        func sendNextChunk() {
            guard !isStopped else {
                try? handle.close()
                close(connection, id: id)
                return
            }
            if remaining <= 0 {
                try? handle.close()
                close(connection, id: id)
                return
            }
            let chunkSize = Int(min(remaining, 256 * 1024))
            let chunk: Data
            do {
                chunk = try handle.read(upToCount: chunkSize) ?? Data()
            } catch {
                try? handle.close()
                close(connection, id: id)
                return
            }
            if chunk.isEmpty {
                try? handle.close()
                close(connection, id: id)
                return
            }
            remaining -= Int64(chunk.count)
            connection.send(content: chunk, completion: .contentProcessed { [weak self] _ in
                // stop() may have run while this send was in flight; the loop
                // must then close the handle instead of reading further.
                guard let self, !self.isStopped else {
                    try? handle.close()
                    return
                }
                sendNextChunk()
            })
        }
        sendNextChunk()
    }

    private func serveSubtitles(on connection: NWConnection, id: UUID, rangeHeader: String?, isHead: Bool) {
        guard let subtitleData else {
            finish(connection: connection, id: id, statusLine: "HTTP/1.1 404 Not Found")
            return
        }
        let total = Int64(subtitleData.count)
        let resolved = Self.resolveRange(headerValue: rangeHeader, totalSize: total)

        if resolved.isUnsatisfiable {
            let header = httpHeader(
                statusLine: "HTTP/1.1 416 Range Not Satisfiable",
                contentType: Self.mediaContentType(forPathExtension: "vtt"),
                contentLength: 0,
                contentRange: "bytes */\(total)",
                includeAcceptRanges: true
            )
            send(header, on: connection) { [weak self] in
                self?.close(connection, id: id)
            }
            return
        }

        let contentRange = resolved.isPartial
            ? "bytes \(resolved.start)-\(resolved.end)/\(total)"
            : nil
        let header = httpHeader(
            statusLine: resolved.isPartial ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK",
            contentType: Self.mediaContentType(forPathExtension: "vtt"),
            contentLength: resolved.contentLength,
            contentRange: contentRange,
            includeAcceptRanges: true
        )
        send(header, on: connection) { [weak self] in
            guard let self else { return }
            if isHead || resolved.contentLength <= 0 {
                self.close(connection, id: id)
                return
            }
            let start = Int(resolved.start)
            let end = Int(resolved.end)
            let slice = subtitleData.subdata(in: start..<min(end + 1, subtitleData.count))
            self.send(slice, on: connection) { [weak self] in
                self?.close(connection, id: id)
            }
        }
    }

    /// Replaces the served WebVTT payload after a late subtitle resolution
    /// (cues arriving after the first load). Safe to call from any thread;
    /// in-flight responses keep their captured Data value.
    func updateSubtitleData(_ data: Data?) {
        // Synchronous barrier so subtitleURL/path reads on the main thread
        // see the new payload immediately.
        queue.sync {
            subtitleData = data
        }
    }

    private func httpHeader(
        statusLine: String,
        contentType: String,
        contentLength: Int64,
        contentRange: String?,
        includeAcceptRanges: Bool
    ) -> Data {
        var lines = [statusLine, "Content-Type: \(contentType)", "Content-Length: \(contentLength)"]
        if includeAcceptRanges { lines.append("Accept-Ranges: bytes") }
        if let contentRange { lines.append("Content-Range: \(contentRange)") }
        lines.append("Access-Control-Allow-Origin: *")
        lines.append("Access-Control-Allow-Methods: GET, HEAD, OPTIONS")
        lines.append("Access-Control-Allow-Headers: Range, Content-Type, Origin, Accept")
        lines.append("Access-Control-Expose-Headers: Accept-Ranges, Content-Range, Content-Length")
        lines.append("Access-Control-Max-Age: 3600")
        lines.append("Connection: close")
        lines.append("Cache-Control: no-store")
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    private func send(_ data: Data, on connection: NWConnection, completion: @escaping () -> Void) {
        connection.send(content: data, completion: .contentProcessed { _ in completion() })
    }

    /// Sends a bare status response with an empty body, then closes.
    private func finish(connection: NWConnection, id: UUID, statusLine: String) {
        let header = httpHeader(
            statusLine: statusLine,
            contentType: "text/plain; charset=utf-8",
            contentLength: 0,
            contentRange: nil,
            includeAcceptRanges: false
        )
        send(header, on: connection) { [weak self] in
            self?.close(connection, id: id)
        }
    }

    private func close(_ connection: NWConnection, id: UUID) {
        connections[id] = nil
        connection.cancel()
    }

    private func fileSize(of url: URL) -> Int64 {
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? NSNumber {
            return size.int64Value
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return 0 }
        defer { try? handle.close() }
        return (try? handle.seekToEnd()).flatMap { Int64($0) } ?? 0
    }
}
#endif
