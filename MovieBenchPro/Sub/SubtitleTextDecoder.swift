import Foundation

/// Byte to text conversion for subtitle files.
///
/// The order in `decode` is the contract from docs/ARKITEKTUR.md section 4 and
/// must not be rearranged: BOM, declared charset, null-byte heuristic, strict
/// UTF-8, then Windows-1252. Danish letters (Ã¦ Ã¸ Ã¥ Ã† Ã˜ Ã…) have to survive every
/// path.
enum SubtitleTextDecoder {

    /// Byte-order marks, longest first so FF FE 00 00 would not be mistaken
    /// for plain UTF-16LE.
    private static let utf8BOM: [UInt8] = [0xEF, 0xBB, 0xBF]
    private static let utf16LEBOM: [UInt8] = [0xFF, 0xFE]
    private static let utf16BEBOM: [UInt8] = [0xFE, 0xFF]

    static func decode(data: Data, declaredCharset: String?) -> String {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else { return "" }

        // 1. Byte-order mark wins over everything else.
        if bytes.starts(with: utf8BOM) {
            let body = Array(bytes.dropFirst(utf8BOM.count))
            if let text = strictUTF8(body) { return text }
        }
        if bytes.starts(with: utf16LEBOM) {
            let body = Array(bytes.dropFirst(utf16LEBOM.count))
            if let text = decodeUTF16(body, littleEndian: true) { return text }
        }
        if bytes.starts(with: utf16BEBOM) {
            let body = Array(bytes.dropFirst(utf16BEBOM.count))
            if let text = decodeUTF16(body, littleEndian: false) { return text }
        }

        // 2. A charset the source declared (only links carry one).
        if let declaredCharset, let text = decodeDeclared(bytes, charset: declaredCharset) {
            return text
        }

        // 3. Many zero bytes on one side means UTF-16 without a BOM.
        if let littleEndian = utf16Guess(bytes) {
            if let text = decodeUTF16(bytes, littleEndian: littleEndian) { return text }
        }

        // 4. Strict UTF-8.
        if let text = strictUTF8(bytes) { return text }

        // 5. Windows-1252, the default for old SRT files on Windows.
        if let text = decodeWindows1252(bytes) { return text }

        // Nothing above accepted the bytes. Lossy UTF-8 keeps the caller able
        // to tell "garbage" (U+FFFD present) from "empty".
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: - Steps

    private static func strictUTF8(_ bytes: [UInt8]) -> String? {
        // Reject a leading U+FEFF that survived a BOM strip, otherwise callers
        // would get a zero-width character glued to the first cue number.
        guard let text = String(data: Data(bytes), encoding: .utf8) else { return nil }
        return stripLeadingBOMCharacter(text)
    }

    private static func decodeUTF16(_ bytes: [UInt8], littleEndian: Bool) -> String? {
        guard !bytes.isEmpty, bytes.count % 2 == 0 else { return nil }
        let encoding: String.Encoding = littleEndian ? .utf16LittleEndian : .utf16BigEndian
        guard let text = String(data: Data(bytes), encoding: encoding) else { return nil }
        return stripLeadingBOMCharacter(text)
    }

    private static func stripLeadingBOMCharacter(_ text: String) -> String {
        guard text.hasPrefix("\u{FEFF}") else { return text }
        return String(text.dropFirst())
    }

    /// Windows-1252 has five unassigned bytes (81, 8D, 8F, 90, 9D). Some
    /// Foundation versions fail on them, others hand back the matching C1
    /// control; both count as "not Windows-1252" here so the result is the
    /// same on every platform.
    private static func decodeWindows1252(_ bytes: [UInt8]) -> String? {
        guard let text = String(data: Data(bytes), encoding: .windowsCP1252) else { return nil }
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x81, 0x8D, 0x8F, 0x90, 0x9D:
                return nil
            default:
                continue
            }
        }
        return text
    }

    private static func decodeDeclared(_ bytes: [UInt8], charset: String) -> String? {
        let name = charset
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            .lowercased()

        switch name {
        case "utf-8", "utf8":
            return strictUTF8(bytes)
        case "utf-16", "utf16":
            // "UTF-16" alone is ambiguous; the zero bytes decide.
            let littleEndian = utf16Guess(bytes) ?? true
            return decodeUTF16(bytes, littleEndian: littleEndian)
        case "utf-16le", "utf16le", "utf-16-le":
            return decodeUTF16(bytes, littleEndian: true)
        case "utf-16be", "utf16be", "utf-16-be":
            return decodeUTF16(bytes, littleEndian: false)
        case "windows-1252", "windows1252", "cp1252", "cp-1252", "1252":
            return decodeWindows1252(bytes)
        case "iso-8859-1", "iso8859-1", "latin1", "latin-1":
            return String(data: Data(bytes), encoding: .isoLatin1)
        case "iso-8859-15", "iso8859-15", "latin9", "latin-9":
            let cf = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.isoLatin9.rawValue))
            return String(data: Data(bytes), encoding: String.Encoding(rawValue: cf))
        default:
            // Unknown label: fall through to the heuristic and UTF-8 steps.
            return nil
        }
    }

    /// Looks at the first 256 bytes. A byte stream of Latin/ASCII text stored
    /// as UTF-16 is roughly half zero bytes, and they all sit on the same side.
    /// Returns nil when the pattern is too weak to call.
    private static func utf16Guess(_ bytes: [UInt8]) -> Bool? {
        let window = Array(bytes.prefix(256))
        guard window.count >= 8 else { return nil }

        var zerosAtEven = 0
        var zerosAtOdd = 0
        for (index, byte) in window.enumerated() where byte == 0 {
            if index % 2 == 0 { zerosAtEven += 1 } else { zerosAtOdd += 1 }
        }

        let zeros = zerosAtEven + zerosAtOdd
        // Under a quarter zero bytes there is no UTF-16 signal at all.
        guard zeros >= window.count / 4 else { return nil }

        if zerosAtOdd > zerosAtEven * 2 { return true }   // "H\0e\0l\0" -> LE
        if zerosAtEven > zerosAtOdd * 2 { return false }  // "\0H\0e\0l" -> BE
        return nil
    }
}
