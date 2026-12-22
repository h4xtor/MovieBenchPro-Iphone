import SwiftUI

enum SettingsKeys {
    static let standardSubtitleSize = "standardTekstStoerrelse"
}

// Settings screen: default subtitle size, OpenSubtitles key in the
// Keychain, and deletion of local history and favorites.
struct SettingsView: View {
    @ObservedObject var library: LibraryStore
    @AppStorage(SettingsKeys.standardSubtitleSize) private var standardSize: Int = 1
    @State private var keyText = ""
    @State private var hasSavedKey: Bool = KeychainHelper.hasKey
    @State private var statusText: String?

    private let sizeLabels = ["Lille", "Normal", "Stor", "Ekstra stor"]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Undertekster")) {
                    Picker("Standardtekststørrelse", selection: $standardSize) {
                        ForEach(0..<4, id: \.self) { step in
                            Text(sizeLabels[step]).tag(step)
                        }
                    }
                    .accessibilityIdentifier("indstillinger.tekststoerrelse")
                    .pickerStyle(.menu)
                }

                Section(
                    header: Text("OpenSubtitles"),
                    footer: Text("Nøglen gemmes kun i nøgleringen på denne enhed og vises aldrig i klar tekst.")
                ) {
                    Text(hasSavedKey ? "Nøgle gemt: ••••••••" : "Ingen nøgle gemt")
                        .foregroundColor(AppColors.textDim)

                    SecureField("OpenSubtitles-nøgle", text: $keyText)
                        .accessibilityIdentifier("indstillinger.noegle")

                    Button("Gem nøgle") {
                        saveKey()
                    }
                    .accessibilityIdentifier("indstillinger.gemnoegle")

                    Button("Slet nøgle") {
                        deleteKey()
                    }
                    .foregroundColor(AppColors.danger)
                    .accessibilityIdentifier("indstillinger.sletnoegle")
                }

                if let statusText {
                    Section {
                        Text(statusText)
                            .foregroundColor(AppColors.textDim)
                    }
                }

                Section(header: Text("Data")) {
                    Button("Slet historik og favoritter") {
                        library.reset()
                        statusText = "Historik og favoritter er slettet."
                    }
                    .foregroundColor(AppColors.danger)
                    .accessibilityIdentifier("indstillinger.ryddata")
                }
            }
            .navigationTitle("Indstillinger")
        }
        .accessibilityIdentifier("skaerm.indstillinger")
    }

    private func saveKey() {
        let trimmed = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusText = "Indtast en nøgle først."
            return
        }
        if KeychainHelper.save(key: trimmed) {
            hasSavedKey = true
            keyText = ""
            statusText = "Nøglen er gemt."
        } else {
            statusText = AppPlaybackError.subtitleSearchFailed.message
        }
    }

    private func deleteKey() {
        KeychainHelper.deleteKey()
        hasSavedKey = false
        keyText = ""
        statusText = "Nøglen er slettet."
    }
}
