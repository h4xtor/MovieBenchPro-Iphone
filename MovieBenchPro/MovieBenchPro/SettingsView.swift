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
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        subtitleCard
                        keyCard
                        if let statusText {
                            statusBanner(statusText)
                        }
                        dataCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 32)
                }
            }
            .navigationBarHidden(true)
        }
        .accessibilityIdentifier("skaerm.indstillinger")
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppColors.surfaceAlt)
                    .frame(width: 42, height: 42)
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColors.accentAlt)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Indstillinger")
                    .font(AppFonts.title(30))
                    .foregroundColor(AppColors.text)
                Text("Personligt, nøgler og data")
                    .font(AppFonts.body(13))
                    .foregroundColor(AppColors.textDim)
            }
            Spacer(minLength: 0)
        }
    }

    private func cardTitle(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(AppColors.accentAlt)
            Text(text.uppercased())
                .font(AppFonts.caption(12))
                .tracking(1.4)
                .foregroundColor(AppColors.textFaint)
        }
    }

    // MARK: - Undertekster

    private var subtitleCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Undertekster", icon: "captions.bubble.fill")
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Standardtekststørrelse")
                        .font(AppFonts.body(15))
                        .foregroundColor(AppColors.text)
                    Text("Bruges når en tekst ikke selv har en størrelse")
                        .font(AppFonts.caption(12))
                        .foregroundColor(AppColors.textFaint)
                }
                Spacer(minLength: 8)
                Picker("Standardtekststørrelse", selection: $standardSize) {
                    ForEach(0..<4, id: \.self) { step in
                        Text(sizeLabels[step]).tag(step)
                    }
                }
                .pickerStyle(.menu)
                .accentColor(AppColors.accentAlt)
                .accessibilityIdentifier("indstillinger.tekststoerrelse")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appCard(radius: 18)
    }

    // MARK: - OpenSubtitles

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("OpenSubtitles", icon: "key.fill")
            HStack(spacing: 8) {
                Image(systemName: hasSavedKey ? "checkmark.seal.fill" : "lock.fill")
                    .foregroundColor(hasSavedKey ? AppColors.mint : AppColors.textFaint)
                Text(hasSavedKey ? "Nøgle gemt: ••••••••" : "Ingen nøgle gemt")
                    .font(AppFonts.body(14))
                    .foregroundColor(hasSavedKey ? AppColors.text : AppColors.textDim)
            }
            SecureField("OpenSubtitles-nøgle", text: $keyText)
                .font(AppFonts.body(15))
                .foregroundColor(AppColors.text)
                .textFieldStyle(PlainTextFieldStyle())
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppColors.backgroundHigh)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AppColors.hairlineStrong, lineWidth: 1)
                )
                .accessibilityIdentifier("indstillinger.noegle")

            HStack(spacing: 10) {
                Button("Gem nøgle") {
                    saveKey()
                }
                .buttonStyle(PrimaryActionButtonStyle(fullWidth: true))
                .accessibilityIdentifier("indstillinger.gemnoegle")

                Button("Slet nøgle") {
                    deleteKey()
                }
                .buttonStyle(SecondaryActionButtonStyle(fullWidth: true, tint: AppColors.danger))
                .accessibilityIdentifier("indstillinger.sletnoegle")
            }

            Text("Nøglen gemmes kun i nøgleringen på denne enhed og vises aldrig i klar tekst.")
                .font(AppFonts.caption(12))
                .foregroundColor(AppColors.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appCard(radius: 18)
    }

    private func statusBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundColor(AppColors.accentAlt)
            Text(text)
                .font(AppFonts.body(14))
                .foregroundColor(AppColors.textDim)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .appCard(radius: 14, fill: AppColors.accentSoft)
    }

    // MARK: - Data

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("Data", icon: "internaldrive.fill")
            Text("Historik og favoritter ligger kun på denne enhed.")
                .font(AppFonts.body(14))
                .foregroundColor(AppColors.textDim)
            Button {
                library.reset()
                statusText = "Historik og favoritter er slettet."
            } label: {
                Label("Slet historik og favoritter", systemImage: "trash")
            }
            .buttonStyle(SecondaryActionButtonStyle(fullWidth: true, tint: AppColors.danger))
            .accessibilityIdentifier("indstillinger.ryddata")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .appCard(radius: 18)
    }

    // MARK: - Actions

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
