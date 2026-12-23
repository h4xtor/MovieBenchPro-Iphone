import Foundation

// One catalogue entry: a site plus its mirrors.
// Exact mirror of Site.java from the Android app.
struct Site: Identifiable, Equatable, Hashable {
    let name: String
    let url: String
    let note: String
    let mirrors: [String]

    init(name: String, url: String, note: String?, mirrors: [String] = []) {
        self.name = name
        self.url = url
        self.note = note ?? ""
        self.mirrors = mirrors
    }

    var id: String {
        name
    }

    var allUrls: [String] {
        [url] + mirrors
    }
}

extension Site: CustomStringConvertible {
    var description: String {
        name
    }
}
