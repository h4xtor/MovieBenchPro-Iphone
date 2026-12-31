import Foundation

// The bench's site drawer. Order is deliberate: first section is the daily driver.
// Exact mirror of Catalog.java from the Android app.
struct Catalog {
    enum Row: Identifiable, Equatable {
        case header(String)
        case site(Site)

        var id: String {
            switch self {
            case .header(let text):
                return "header:\(text)"
            case .site(let site):
                return "site:\(site.name)"
            }
        }

        var isHeader: Bool {
            switch self {
            case .header:
                return true
            case .site:
                return false
            }
        }
    }

    /// First page the app opens with. Cinejoy is the daily driver, so it is
    /// both the launch page and the Home button target in the browser.
    static let defaultSiteName = "Cinejoy"
    static let defaultURL = "https://cinejoy.pk/"

    let rows: [Row]

    init(rows: [Row]) {
        self.rows = rows
    }

    var sites: [Site] {
        rows.compactMap { row in
            if case .site(let site) = row {
                return site
            }
            return nil
        }
    }

    static func build() -> Catalog {
        var rows: [Row] = []

        func add(_ header: String) {
            rows.append(.header(header))
        }

        func add(_ name: String, _ url: String, _ note: String, _ mirrors: String...) {
            rows.append(.site(Site(name: name, url: url, note: note, mirrors: mirrors)))
        }

        add("4K · AUTO-NEXT · DAILY DRIVERS")
        add("Movy", "https://www.movy.sx/", "4K · auto-next · watchlists")
        add("Cinejoy", "https://cinejoy.pk/", "film · serier · anime · auto-next")
        add("7Movies", "https://7movies.ac/", "4K · anime · auto-next",
            "https://7movies.ws/", "https://7domains.fans/")
        add("Atlantic", "https://atlantic.bz/", "4K · auto-next", "https://fprime.at/")
        add("ShuttleTV", "https://shuttletv.pk/", "ren aggregator · eget player",
            "https://shuttletv.cr/", "https://shuttletv.su/", "https://shuttletv.me/")
        add("FlyStream", "https://flystream.net/", "4K · auto-next")
        add("Vivarium", "https://vivarium.su/", "4K · auto-next")
        add("CorsFlix", "https://watch.corsflix.net/", "samme skuffe som Rive",
            "https://corsflix.net/", "https://watch.corsflix.dpdns.org/")
        add("Flixer", "https://flixer.gd/", "auto-next",
            "https://flixer.su/", "https://flixer.cx/", "https://hexa.su/")

        add("FLERE I SAMME SKUFFE")
        add("MeowTV", "https://meowtv.ru/", "anime · serier", "https://flickystream.mov/")
        add("SweetFox", "https://sweetfox.app/", "aggregator", "https://67movies.st/")
        add("ArrowTV", "https://arrowtv.net/", "anime · serier", "https://www.cinezo.st/")
        add("Ghostflix", "https://ghostflix.st/", "invite-baseret", "https://redflix.one/")
        add("dulo", "https://dulo.mov/", "4K · auto-next")
        add("BingeBang", "https://bingebang.st/", "4K · auto-next")
        add("Nexa", "https://nexa.mov/", "4K")
        add("Reelix", "https://reelix.ac/", "auto-next", "https://coreflix.tv/")

        add("P-STREAM FORKS · EGNE KILDER")
        add("Cinecat", "https://cinecat.eu/", "4K")
        add("Aether", "https://aether.st/", "4K", "https://aether.cx/", "https://aether.ist/")
        add("kstream", "https://kdesa.stream/", "mirror: kdesa.app", "https://kdesa.app/")
        add("Cinefork", "https://cinefork.net/", "4K")
        add("StreamWatch", "https://streamwatch.online/", "P-Stream",
            "https://pstream.site/", "https://streamwatch.pages.dev/")
        add("P-Stream kilder (GitHub)", "https://github.com/fmhy/edit/blob/main/docs/.vitepress/notes/movie-web-sources.md",
            "kopiér source-lister herfra")

        add("DEDICATED SERVER · STABILT PLAYER")
        add("Cno", "https://cno.to/", "beta: beta.cno.to", "https://beta.cno.to/")
        add("PressPlay", "https://pressplayx.to/", "dedicated player")
        add("Flixtrz", "https://flixtrz.com/", "auto-next")
        add("CyberMovies", "https://cybermovies.ru/", "auto-next")
        add("Q62", "https://q62flix.ws/", "film · serier")

        return Catalog(rows: rows)
    }
}
