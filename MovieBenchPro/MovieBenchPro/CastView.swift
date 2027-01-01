import SwiftUI

// TV picker. Presented only when CastAvailability.isSupported is true.
// Both app targets link Google Cast (4.8.6 on iOS 16, 4.8.4 on iOS 15),
// so the Cast button exists in both editions. "Forbind" connects to the
// chosen device even when no local item is loaded (web player flow).
struct CastView: View {
    @ObservedObject var playerController: PlayerController
    @ObservedObject var castModel: CastSessionModel
    // Called right after "Forbind" has started the connection. The web
    // player uses it to close the picker so the queued stream is sent.
    var onConnected: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDevice: CastDevice?

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                VStack(alignment: .leading, spacing: 16) {
                    castContent(model: castModel)
                    Spacer()
                }
                .padding(16)
            }
            .navigationTitle("Vælg TV")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Luk") {
                        dismiss()
                    }
                    .foregroundColor(AppColors.text)
                }
            }
        }
        .accessibilityIdentifier("skaerm.cast")
        .onAppear {
            castModel.startDiscovery()
        }
        .onDisappear {
            // If the picker is dismissed while Danish cues are still being
            // prepared, discard the late result instead of connecting later.
            if playerController.subtitlePreparationMessage != nil {
                playerController.cancelCastPreparation()
            }
            castModel.stopDiscovery()
        }
    }

    @ViewBuilder
    private func castContent(model: CastSessionModel) -> some View {
        Text(Self.danishText(for: model.state))
            .font(AppFonts.body(15))
            .foregroundColor(AppColors.textDim)
            .accessibilityIdentifier("cast.status")

        if model.isSubtitleActive {
            Text("Dansk aktiv")
                .foregroundColor(AppColors.accent)
                .accessibilityIdentifier("cast.dansk")
        }

        if let preparation = playerController.subtitlePreparationMessage {
            HStack(spacing: 10) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: AppColors.accent))
                Text(preparation)
                    .font(.footnote)
                    .foregroundColor(AppColors.textDim)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(preparation)
        }

        if model.devices.isEmpty {
            Text(AppPlaybackError.castNotFound.message)
                .foregroundColor(AppColors.textDim)
        } else {
            List {
                ForEach(model.devices) { device in
                    Button {
                        selectedDevice = device
                    } label: {
                        HStack {
                            Image(systemName: "tv")
                            Text(device.name)
                                .lineLimit(1)
                            Spacer()
                            if selectedDevice?.id == device.id {
                                Image(systemName: "checkmark")
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .foregroundColor(AppColors.text)
                    .listRowBackground(AppColors.surface)
                    .accessibilityIdentifier("cast.enhed")
                }
            }
            .listStyle(.plain)
            .frame(height: 240)
        }

        Button("Forbind") {
            if let device = selectedDevice ?? model.devices.first {
                playerController.startCasting(to: device)
                onConnected?()
            }
        }
        .accessibilityIdentifier("cast.forbind")
        .disabled(model.devices.isEmpty || playerController.subtitlePreparationMessage != nil)
        .font(AppFonts.heading(16))
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(AppColors.accent)
        .foregroundColor(.white)
        .cornerRadius(12)
        .opacity(model.devices.isEmpty || playerController.subtitlePreparationMessage != nil ? 0.4 : 1)

        Button(model.isSubtitleActive ? "Slå dansk tekst fra på TV" : "Slå dansk tekst til på TV") {
            model.setSubtitleEnabled(!model.isSubtitleActive)
        }
        .accessibilityIdentifier("cast.tekst")
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(AppColors.surfaceAlt)
        .foregroundColor(AppColors.text)
        .cornerRadius(12)

        Button("Stop cast") {
            playerController.stopCasting()
        }
        .accessibilityIdentifier("cast.stop")
        .foregroundColor(AppColors.danger)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    static func danishText(for state: CastState) -> String {
        switch state {
        case .idle:
            return "Klar"
        case .connecting:
            return "Forbinder…"
        case .loading:
            return "Indlæser…"
        case .playing:
            return "Afspiller"
        case .paused:
            return "Pause"
        case .seeking:
            return "Spoler"
        case .reconnecting:
            return "Genforbinder…"
        case .stopped:
            return "Stoppet"
        case .error(let message):
            return message
        }
    }
}
