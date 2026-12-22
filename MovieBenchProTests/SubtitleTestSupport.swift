import Foundation
import XCTest

/// Helpers shared by the subtitle tests. Everything is built in memory; the
/// only files touched are the generated fixtures under `fixtures/`.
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

    /// Danish text used across the decoding tests.
    static let dansk = "æøå ÆØÅ rød grød med fløde"
}

/// Finds the generated fixtures. The test bundle is preferred; when the project
/// has not added them as resources yet, the repository checkout is searched
/// from the source file's own path, so the tests run either way.
enum FixtureLocator {

    static let folderName = "fixtures"

    private static let searchStart: URL = {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // MovieBenchProTests
            .deletingLastPathComponent()   // repository root
    }()

    static func url(_ fileName: String) -> URL? {
        if let bundled = Bundle(for: FixtureBundleToken.self)
            .url(forResource: fileName, withExtension: nil) {
            return bundled
        }
        let direct = searchStart.appendingPathComponent(folderName).appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: direct.path) { return direct }
        return nil
    }

    static func data(_ fileName: String) throws -> Data {
        guard let url = url(fileName) else {
            throw XCTSkip("fixture \(fileName) mangler i repoet")
        }
        return try Data(contentsOf: url)
    }

    /// Required by `Bundle(for:)`; never instantiated.
    final class FixtureBundleToken: NSObject {}
}
