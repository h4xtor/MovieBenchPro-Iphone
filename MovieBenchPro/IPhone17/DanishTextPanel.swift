import SwiftUI
import Translation

/// The iPhone 17 controls under the player: make Danish text, then send it along to the TV.
struct DanishTextPanel: View {
    @ObservedObject var danish: DanishText
    @ObservedObject var controller: PlayerController
    @AppStorage("filmensSprog") private var spoken = "en-US"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !danish.canTranslate {
                note(AppPlaybackError.translationUnsupported.message, id: "tekst.kraever")
            }
            if let languages = danish.languages, !languages.isEmpty {
                languagePicker(languages)
            }

            Button {
                if let language { danish.makeSubtitles(for: controller, spoken: language) }
            } label: {
                Label("Lav danske undertekster", systemImage: "captions.bubble")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("tekst.lavdansk")
            .background(AppColors.accentGradient)
            .foregroundColor(AppColors.text)
            .cornerRadius(10)
            .disabled(danish.isBusy || language == nil)

            Button {
                danish.prepareAirPlay(for: controller)
            } label: {
                Label("Gør klar til AirPlay med tekst", systemImage: "airplay.video")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("tekst.airplay")
            .controlChip()
            .disabled(danish.isBusy || controller.isCastingActive || controller.subtitleTimeline.cues.isEmpty)

            status
        }
        .task { await danish.loadLanguages() }
    }

    private var language: Locale? {
        danish.languages?.first { $0.identifier(.bcp47) == spoken }
    }

    private func languagePicker(_ languages: [Locale]) -> some View {
        HStack {
            Text("Sprog i filmen")
                .foregroundColor(AppColors.textDim)
            Spacer()
            Picker("Sprog i filmen", selection: $spoken) {
                ForEach(languages, id: \.identifier) { locale in
                    Text(DanishText.name(of: locale)).tag(locale.identifier(.bcp47))
                }
            }
            .tint(AppColors.text)
            .accessibilityIdentifier("tekst.sprog")
            .disabled(danish.isBusy)
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var status: some View {
        switch danish.phase {
        case .idle:
            EmptyView()
        case .busy(let text, let part):
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    note(text)
                    // Without a number the bar only shows that work is going on.
                    ProgressView(value: part)
                        .tint(AppColors.accent)
                }
                Button("Stop") { danish.stop() }
                    .frame(minWidth: 64, minHeight: 44)
                    .accessibilityIdentifier("tekst.stop")
                    .controlChip()
            }
        case .ready(let text):
            note(
                danish.isOutdated(controller.subtitleTimeline)
                    ? "Teksten er ændret. Gør klar til AirPlay igen, så får TV'et den nye."
                    : text,
                color: AppColors.text
            )
        case .failed(let text):
            note(text, color: AppColors.danger)
        }
    }

    private func note(
        _ text: String,
        color: Color = AppColors.textDim,
        id: String = "tekst.danskstatus"
    ) -> some View {
        Text(text)
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
    }
}

extension View {
    /// Must sit on a view that stays on screen: iOS shows its language download from here.
    func danishText(_ danish: DanishText) -> some View {
        translationTask(danish.languageRequest) { session in
            await danish.languagesReady(session)
        }
        .onDisappear { danish.close() }
    }
}
