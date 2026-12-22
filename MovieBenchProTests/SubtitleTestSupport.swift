import Foundation
import XCTest

/// Helpers shared by the subtitle tests. Everything is built in memory; the
/// unit tests read no files from disk and need no network.
enum TestData {

    /// ASCII plus the Danish letters, in the requested encoding.
    static func text(_ value: String, as encoding: String.Encoding) -> Data {
        guard let data = value.data(using: encoding) else {
            preconditionFailure("Could not encode test string as \(encoding)")
        }
        return data
    }

    /// UTF-16 without a byte-order mark. Foundation cannot produce this
    /// directly from a String, so the code units are written by hand.
    static func utf16WithoutBOM(_ value: String, littleEndian: Bool) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(value.utf16.count * 2)
        for unit in value.utf16 {
            let high = UInt8(truncatingIfNeeded: unit >> 8)
            let low = UInt8(truncatingIfNeeded: unit & 0xFF)
            if littleEndian {
                bytes.append(low)
                bytes.append(high)
            } else {
                bytes.append(high)
                bytes.append(low)
            }
        }
        return Data(bytes)
    }

    static func utf16(_ value: String, littleEndian: Bool, withBOM: Bool) -> Data {
        var data = utf16WithoutBOM(value, littleEndian: littleEndian)
        guard withBOM else { return data }
        let bom: [UInt8] = littleEndian ? [0xFF, 0xFE] : [0xFE, 0xFF]
        data.insert(contentsOf: bom, at: 0)
        return data
    }

    static func utf8WithBOM(_ value: String) -> Data {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(text(value, as: .utf8))
        return data
    }

    /// Decodes a base64 literal that was produced from the exact bytes of a
    /// test fixture, so the tests carry their own fixtures.
    static func base64(_ literal: String) -> Data {
        let compact = literal
            .split(whereSeparator: { $0.isWhitespace })
            .joined()
        guard let data = Data(base64Encoded: compact) else {
            preconditionFailure("Invalid base64 fixture literal")
        }
        return data
    }

    /// Danish text used across the decoding tests.
    static let dansk = "æøå ÆØÅ rød grød med fløde"
}
