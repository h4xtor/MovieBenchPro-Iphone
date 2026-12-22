import SwiftUI

// Catalogue screen, mirroring MainActivity.java: live search filter,
// "Senest brugte" horizontal row, responsive grid (2 columns on iPhone
// portrait, 3-5 on iPad/landscape), tap or long-press opens the mirror
// picker for sites with mirrors.
struct CatalogView: View {
    @ObservedObject var library: LibraryStore
    var onOpenSite: (Site, String) -> Void

    @State private var query = ""
    @State private var mirrorSite: Site?
    @State private var width: CGFloat = 0

    private let catalog = Catalog.build()

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                TextField("Søg efter side", text: $query)
                    .accessibilityIdentifier("katalog.soeg")
                    .keyboardType(.default)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(12)
                    .background(AppColors.surface)
                    .foregroundColor(AppColors.text)
                    .cornerRadius(12)
                    .padding(16)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        recentsSection

                        ForEach(filteredSections, id: \.header) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(section.header)
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundColor(AppColors.textDim)
                                    .accessibilityIdentifier("katalog.sektion")

                                LazyVGrid(columns: gridColumns, spacing: 12) {
                                    ForEach(section.sites) { site in
                                        siteCard(site)
                                    }
                                }
                            }
                        }

                        if filteredSections.isEmpty {
                            Text("Ingen sider matcher søgningen.")
                                .foregroundColor(AppColors.textDim)
                                .accessibilityIdentifier("katalog.tom")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(AppColors.background)
            .navigationTitle("Katalog")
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

    @ViewBuilder
    private var recentsSection: some View {
        let byName = Dictionary(uniqueKeysWithValues: catalog.sites.map { ($0.name, $0) })
        let recents = library.recentSiteNames().compactMap { byName[$0] }
        if !recents.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Senest brugte")
                    .font(.headline)
                    .foregroundColor(AppColors.text)
                    .accessibilityIdentifier("katalog.recent.titel")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recents) { site in
                            Button(site.name) {
                                open(site, url: site.url)
                            }
                            .accessibilityIdentifier("katalog.recents")
                            .foregroundColor(AppColors.text)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(AppColors.surfaceAlt)
                            .cornerRadius(22)
                        }
                    }
                }
            }
        }
    }

    private func siteCard(_ site: Site) -> some View {
        Button {
            open(site, url: site.url)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(site.name)
                    .font(.headline)
                    .foregroundColor(AppColors.text)
                    .lineLimit(2)
                if !site.note.isEmpty {
                    Text(site.note)
                        .font(.caption)
                        .foregroundColor(AppColors.textDim)
                        .lineLimit(2)
                }
                if !site.mirrors.isEmpty {
                    Text("\(site.mirrors.count) spejl\(site.mirrors.count == 1 ? "" : "e")")
                        .font(.caption2)
                        .foregroundColor(AppColors.accent)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .padding(12)
            .background(AppColors.surface)
            .cornerRadius(14)
        }
        .accessibilityIdentifier("katalog.side")
        .accessibilityLabel(site.name)
        .onLongPressGesture {
            if !site.mirrors.isEmpty {
                mirrorSite = site
            }
        }
    }

    private func mirrorButtons(for site: Site) -> [ActionSheet.Button] {
        var buttons: [ActionSheet.Button] = site.allUrls.enumerated().map { index, url in
            .default(Text(index == 0 ? "Primær: \(url)" : url).accessibilityIdentifier("katalog.spejl")) {
                library.pushRecentSite(site.name)
                onOpenSite(site, url)
            }
        }
        buttons.append(.cancel(Text("Annuller")))
        return buttons
    }

    private func open(_ site: Site, url: String) {
        if site.mirrors.isEmpty {
            library.pushRecentSite(site.name)
            onOpenSite(site, url)
        } else {
            // Sites with mirrors always show the picker first (primary + mirrors).
            mirrorSite = site
        }
    }
}
