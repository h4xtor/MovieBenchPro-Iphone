import Foundation

// Small byte helpers shared by the header sniffing. All indices are checked;
// a truncated buffer yields "no problem" instead of a crash.
extension ContainerGate {

    static func has(_ b: [UInt8], _ at: Int, _ s: String) -> Bool {
        let bytes = Array(s.utf8)
        guard at >= 0, b.count >= at + bytes.count else { return false }
        for (offset, byte) in bytes.enumerated() where b[at + offset] != byte { return false }
        return true
    }

    /// First index of `type` at or after `from`, as in CodecGate.find.
    static func find(_ b: [UInt8], _ type: String, from: Int) -> Int {
        let needle = Array(type.utf8)
        guard !needle.isEmpty else { return -1 }
        var i = max(from, 4)
        while i + needle.count <= b.count {
            if b[i] == needle[0] {
                var hit = true
                for k in 1..<needle.count where b[i + k] != needle[k] { hit = false; break }
                if hit { return i }
            }
            i += 1
        }
        return -1
    }

    /// Dolby descriptor inside a PMT entry: registration descriptor 0x05 with
    /// "AC-3"/"EAC3", or a stream with a private descriptor that says so.
    static func dolby(_ b: [UInt8], es: Int, end: Int) -> Bool {
        var d = es + 5
        while d + 2 <= end {
            let tag = b[d]
            if tag == 0x6A || tag == 0x7A { return true }
            let length = Int(b[d + 1])
            if length <= 0 { break }
            d += 2 + length
        }
        return false
    }

    /// Scans the AAC packets for the ADTS header and reads its channel
    /// configuration. Only stereo and mono are safe on the phone.
    static func aacProblem(_ b: [UInt8], pid: Int) -> Bool {
        var p = 0
        while p + tsPacket <= b.count && b[p] == 0x47 {
            defer { p += tsPacket }
            let packetPid = (Int(b[p + 1] & 0x1F) << 8) | Int(b[p + 2])
            guard packetPid == pid else { continue }

            // The payload starts after the adaptation field when one is there.
            var at = p + 4
            if (b[p + 3] & 0x20) != 0 {
                let adaptationLength = Int(b[at])
                at += 1 + adaptationLength
            }
            var i = max(at, p + 4)
            let end = min(p + tsPacket, b.count)
            while i + 2 < end {
                if b[i] == 0xFF && (b[i + 1] & 0xF0) == 0xF0 {
                    let config = Int((b[i + 2] >> 2) & 0x07)
                    return config > 2
                }
                i += 1
            }
        }
        return false
    }
}
