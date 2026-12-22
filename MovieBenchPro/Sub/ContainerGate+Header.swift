import Foundation

// Byte sniffing for the container gate: the first bytes of a file say what it
// is even when the name lies. Ported from the Android app's ContainerGate.
extension ContainerGate {

    /// What the first bytes say, or nil when they say nothing useful.
    /// `mkv`/`webm`/`avi`/`flv`/`ts` map straight onto a verdict; an MP4 header
    /// is checked for the codecs AVFoundation cannot decode.
    public static func verdict(forHeader bytes: [UInt8]) -> Verdict? {
        guard !bytes.isEmpty else { return nil }

        if isMP4(bytes) {
            return mp4HeaderProblem(bytes) ? .needsTranscode : .playable
        }
        if has(bytes, 0, "RIFF") && has(bytes, 8, "AVI ") { return .needsTranscode }
        if has(bytes, 0, "FLV") { return .needsTranscode }
        if bytes.count > 4, bytes[0] == 0x1A, bytes[1] == 0x45, bytes[2] == 0xDF, bytes[3] == 0xA3 {
            // Matroska and WebM share the magic. Both need a remux; the
            // streams inside decide whether a re-encode follows.
            return .needsRemux
        }
        if isTransportStream(bytes) {
            return transportStreamProblem(bytes) ? .needsTranscode : .needsRemux
        }
        return nil
    }

    // MARK: - MP4 / ISO base media

    /// `ftyp` at offset 4, as in CodecGate.isMp4.
    static func isMP4(_ b: [UInt8]) -> Bool {
        b.count > 8 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70
    }

    /// True when the header names a codec iOS cannot decode: Dolby, DTS, AV1,
    /// MPEG-4 part 2, AC-4, or more than two audio channels.
    static func mp4HeaderProblem(_ b: [UInt8]) -> Bool {
        if find(b, "ac-3", from: 0) >= 0 || find(b, "ec-3", from: 0) >= 0 { return true }
        for codec in ["av01", "mp4v", "dtsc", "dtse", "dtsh", "dtsl", "mlpa", "ac-4"] where find(b, codec, from: 0) >= 0 {
            return true
        }
        let mp4a = find(b, "mp4a", from: 0)
        if mp4a >= 0 && mp4a + 22 <= b.count {
            let channels = (Int(b[mp4a + 20]) << 8) | Int(b[mp4a + 21])
            if channels > 2 { return true }
        }
        return false
    }

    // MARK: - MPEG transport stream

    static let tsPacket = 188

    /// Three sync bytes 188 bytes apart.
    static func isTransportStream(_ b: [UInt8]) -> Bool {
        b.count > 2 * tsPacket
            && b[0] == 0x47
            && b[tsPacket] == 0x47
            && b[2 * tsPacket] == 0x47
    }

    /// True when the programme map names audio or video the phone must
    /// re-encode: Dolby, DTS, MPEG-2, HEVC or more than two AAC channels.
    static func transportStreamProblem(_ b: [UInt8]) -> Bool {
        var pmtPid = -1
        var aacPid = -1
        var p = 0
        while p + tsPacket <= b.count && b[p] == 0x47 {
            defer { p += tsPacket }
            let pid = (Int(b[p + 1] & 0x1F) << 8) | Int(b[p + 2])
            let startsSection = (b[p + 1] & 0x40) != 0
            if !startsSection || (pid != 0 && pid != pmtPid) { continue }

            var at = p + 4
            if (b[p + 3] & 0x20) != 0 { at += 1 + Int(b[at]) }
            if at >= p + tsPacket { continue }
            at += 1 + Int(b[at])
            if at + 12 > p + tsPacket { continue }

            let sectionLength = (Int(b[at + 1] & 0x0F) << 8) | Int(b[at + 2])
            let end = min(p + tsPacket, at + 3 + sectionLength - 4)
            if pid == 0 {
                pmtPid = (Int(b[at + 10] & 0x1F) << 8) | Int(b[at + 11])
                continue
            }

            var es = at + 12 + ((Int(b[at + 10] & 0x0F) << 8) | Int(b[at + 11]))
            while es + 5 <= end {
                let type = b[es]
                if type == 0x81 || type == 0x87 || (type == 0x06 && dolby(b, es: es, end: end)) {
                    return true
                }
                if type == 0x82 || type == 0x85 || type == 0x8A { return true }
                if type == 0x01 || type == 0x02 { return true }
                if type == 0x24 { return true }
                if type == 0x0F && aacPid < 0 {
                    aacPid = (Int(b[es + 1] & 0x1F) << 8) | Int(b[es + 2])
                }
                es += 5 + ((Int(b[es + 3] & 0x0F) << 8) | Int(b[es + 4]))
            }
            return aacPid < 0 ? false : aacProblem(b, pid: aacPid)
        }
        return false
    }
}
