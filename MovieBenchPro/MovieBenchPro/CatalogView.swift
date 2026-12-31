import SwiftUI

// Catalogue screen, mirroring MainActivity.java: live search filter,
// "Senest brugte" horizontal row, responsive grid (2 columns on iPhone
// portrait, 3-5 on iPad/landscape), tap opens the site immediately,
// long-press opens the mirror picker for sites with mirrors.
struct CatalogView: View {
    @ObservedObject var library: LibraryStore
    var onOpenSite: (Site, String) -> Void

    @State private var query = ""
    @State private var mirrorSite: Site?
    @State private var width: CGFloat = 0

    private let catalog = Catalog.build()

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(spacing: 0) {
                    header
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            recentsSection

                            ForEach(filteredSections, id: \.header) { section in
                                VStack(alignment: .leading, spacing: 10) {
                                    sectionHeader(section.header)

                                    LazyVGrid(columns: gridColumns, spacing: 12) {
                                        ForEach(section.sites) { site in
                                            siteCard(site)
                                        }
                                    }
                                }
                            }

                            if filteredSections.isEmpty {
                                Text("Ingen sider matcher søgningen.")
                                    .font(AppFonts.body(14))
                                    .foregroundColor(AppColors.textDim)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(16)
                                    .appCard(radius: 16)
                                    .accessibilityIdentifier("katalog.tom")
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 28)
                    }
                }
            }
            .navigationBarHidden(true)
        }
        .accessibilityIdentifier("skaerm.katalog")
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { width = $0 }
            }
        )
        .actionSheet(item: $mirrorSite) { site in
            ActionSheet(
                title: Text(site.name),
                buttons: mirrorButtons(for: site)
            )
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(AppColors.accentAlt)
                Text("Katalog")
                    .font(AppFonts.title(30))
                    .foregroundColor(AppColors.text)
                Spacer(minLength: 0)
                PillBadge(text: "\(catalog.sites.count) sider", tint: AppColors.mint)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(AppColors.textFaint)
                TextField("Søg efter side", text: $query)
                    .accessibilityIdentifier("katalog.soeg")
                    .keyboardType(.default)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(AppFonts.body(15))
                    .foregroundColor(AppColors.text)
                    .textFieldStyle(PlainTextFieldStyle())
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(AppColors.textFaint)
                    }
                    .accessibilityLabel("Ryd søgning")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppColors.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(AppColors.hairlineStrong, lineWidth: 1)
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func sectionHeader(_ text: String) -> some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(AppColors.accentGradient)
                .frame(width: 4, height: 14)
            Text(text.uppercased())
                .font(AppFonts.caption(12))
                .tracking(1.4)
                .foregroundColor(AppColors.textFaint)
                .accessibilityIdentifier("katalog.sektion")
            Spacer(minLength: 0)
        }
    }

    // MARK: - Layout

    private var gridColumns: [GridItem] {
        let count: Int
        if width >= 1200 {
            count = 5
        } else if width >= 900 {
            count = 4
        } else if width >= 600 {
            count = 3
        } else {
            count = 2
        }
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    private struct Section: Identifiable {
        var id: String { header }
        let header: String
        let sites: [Site]
    }

    private var filteredSections: [Section] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var sections: [Section] = []
        var currentHeader = ""
        var currentSites: [Site] = []

        func flush() {
            if !currentSites.isEmpty {
                sections.append(Section(header: currentHeader, sites: currentSites))
                currentSites = []
            }
        }

        for row in catalog.rows {
            switch row {
            case .header(let text):
                flush()
                currentHeader = text
            case .site(let site):
                if q.isEmpty || siteMatches(site, query: q) {
                    currentSites.append(site)
                }
            }
        }
        flush()
        return sections
    }

    private func siteMatches(_ site: Site, query: String) -> Bool {
        let hay = "\(site.name) \(site.note) \(site.url) \(site.mirrors.joined(separator: " "))".lowercased()
        return hay.contains(query)
    }

    // MARK: - Recents

    @ViewBuilder
    private var recentsSection: some View {
        let byName = Dictionary(uniqueKeysWithValues: catalog.sites.map { ($0.name, $0) })
        let recents = library.recentSiteNames().compactMap { byName[$0] }
        if !recents.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Senest brugte")
                    .font(AppFonts.heading(17))
                    .foregroundColor(AppColors.text)
                    .accessibilityIdentifier("katalog.recent.titel")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recents) { site in
                            Button {
                                open(site, url: site.url)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(AppColors.accentAlt)
                                    Text(site.name)
                                        .font(AppFonts.body(14))
                                        .foregroundColor(AppColors.text)
                                }
                                .padding(.horizontal, 14)
                                .frame(minHeight: 40)
                                .glassChip(radius: 20)
                            }
                            .accessibilityIdentifier("katalog.recents")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Site card

    private func siteCard(_ site: Site) -> some View {
        Button {
            open(site, url: site.url)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(AppColors.posterGradient(seed: seed(for: site.name)))
                            .frame(width: 38, height: 38)
                        Text(initials(for: site.name))
                            .font(AppFonts.heading(15))
                            .foregroundColor(.white)
                    }
                    Spacer(minLength: 4)
                    if !site.mirrors.isEmpty {
                        PillBadge(
                            text: "\(site.mirrors.count) spejl\(site.mirrors.count == 1 ? "" : "e")",
                            systemImage: "arrow.triangle.2.circlepath",
                            tint: AppColors.accentAlt
                        )
                    }
                }
                Text(site.name)
                    .font(AppFonts.heading(16))
                    .foregroundColor(AppColors.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !site.note.isEmpty {
                    Text(site.note)
                        .font(AppFonts.caption(12))
                        .foregroundColor(AppColors.textDim)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
            .padding(12)
            .appCard(radius: 16)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityIdentifier("katalog.side")
        .accessibilityLabel(site.name)
        .onLongPressGesture {
            if !site.mirrors.isEmpty {
                mirrorSite = site
            }
        }
    }

    private func initials(for name: String) -> String {
        let letters = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
            .compactMap { $0.first }
            .map(String.init)
            .joined()
        return letters.isEmpty ? "M" : letters.uppercased()
    }

    private func seed(for name: String) -> Int {
        var value = 0
        for scalar in name.unicodeScalars {
            value = (value &* 31 &+ Int(scalar.value)) & 0x7FFF_FFFF
        }
        return value
    }

    private func mirrorButtons(for site: Site) -> [ActionSheet.Button] {
        var buttons: [ActionSheet.Button] = site.allUrls.enumerated().map { index, url in
            .default(Text(index == 0 ? "Primær: \(url)" : url)) {
                library.pushRecentSite(site.name)
                onOpenSite(site, url)
            }
        }
        buttons.append(.cancel(Text("Annuller")))
        return buttons
    }

    private func open(_ site: Site, url: String) {
        // Plain tap always opens the primary URL directly in the browser.
        // Mirrors stay on long-press so browsing never pauses on an action sheet.
        library.pushRecentSite(site.name)
        onOpenSite(site, url)
    }
}
