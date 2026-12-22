import SwiftUI

// TV picker. Presented only when CastAvailability.isSupported is true;
// in the iOS 15 build the Cast button does not exist at all.
struct CastView: View {
    let playerController: PlayerController
    @ObservedObject var castModel: CastSessionModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDevice: CastDevice?

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 16) {
                castContent(model: castModel)
                Spacer()
            }
            .padding(16)
            .background(AppColors.background)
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
            castModel.stopDiscovery()
        }
    }

    @ViewBuilder
    private func castContent(model: CastSessionModel) -> some View {
        Text(Self.danishText(for: model.state))
            .foregroundColor(AppColors.textDim)
            .accessibilityIdentifier("cast.status")

        if model.isSubtitleActive {
            Text("Dansk aktiv")
                .foregroundColor(AppColors.accent)
                .accessibilityIdentifier("cast.dansk")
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
            }
        }
        .accessibilityIdentifier("cast.forbind")
        .disabled(model.devices.isEmpty)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(AppColors.accentGradient)
        .foregroundColor(AppColors.text)
        .cornerRadius(12)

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
