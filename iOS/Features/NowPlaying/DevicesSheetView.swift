import AVKit
import SwiftUI
import UIKit

/// Unified Spotify-style device picker combining This iPhone/iPad, Chromecast devices, and AirPlay & Bluetooth.
struct DevicesSheetView: View {
    let chromecast: ChromecastService
    let isOnline: Bool
    let close: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        if chromecast.isConnected {
                            chromecast.disconnect()
                        }
                        close()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")
                                .font(.title3)
                                .foregroundStyle(!chromecast.isConnected ? Theme.accent : Theme.text)
                                .frame(width: 28)
                            Text(UIDevice.current.userInterfaceIdiom == .pad ? L10n.text("This iPad") : L10n.text("This iPhone"))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(!chromecast.isConnected ? Theme.accent : Theme.text)
                            Spacer()
                            if !chromecast.isConnected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .listRowBackground(Theme.ink2)
                    .accessibilityIdentifier("devices.local")
                }

                Section(L10n.text("Chromecast")) {
                    if !isOnline {
                        Label(L10n.text("Connect to Wi-Fi to cast from your Jellyfin server."), systemImage: "wifi.slash")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .listRowBackground(Theme.ink2)
                            .accessibilityIdentifier("devices.offlineWarning")
                    }

                    if chromecast.devices.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView().tint(Theme.text)
                            Text(L10n.text("Searching for Chromecast devices…"))
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        }
                        .listRowBackground(Theme.ink2)
                        .accessibilityIdentifier("devices.scanning")
                    } else {
                        ForEach(chromecast.devices) { device in
                            let isSelected = chromecast.connectedDevice?.id == device.id
                            Button {
                                if !isSelected {
                                    chromecast.connect(to: device)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "tv.and.mediabox")
                                        .font(.title3)
                                        .foregroundStyle(isSelected ? Theme.accent : Theme.text)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(device.name)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(isSelected ? Theme.accent : Theme.text)
                                        if let model = device.modelName, !model.isEmpty {
                                            Text(model)
                                                .font(.caption)
                                                .foregroundStyle(Theme.muted)
                                        }
                                    }
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Theme.accent)
                                    } else if chromecast.isConnecting {
                                        ProgressView().tint(Theme.text)
                                    }
                                }
                            }
                            .disabled(!isOnline && !isSelected)
                            .listRowBackground(Theme.ink2)
                            .accessibilityIdentifier("devices.cast.\(device.id)")

                            if isSelected {
                                HStack(spacing: 12) {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .foregroundStyle(Theme.muted)
                                        .accessibilityHidden(true)
                                    Slider(
                                        value: Binding(
                                            get: { chromecast.volume },
                                            set: { chromecast.setVolume($0) }
                                        ),
                                        in: 0...1
                                    )
                                    .tint(Theme.accent)
                                    .accessibilityLabel(L10n.text("Volume"))
                                    .accessibilityIdentifier("devices.cast.volume")
                                }
                                .listRowBackground(Theme.ink2)

                                Button(L10n.text("Disconnect"), role: .destructive) {
                                    chromecast.disconnect()
                                }
                                .listRowBackground(Theme.ink2)
                                .accessibilityIdentifier("devices.cast.disconnect")
                            }
                        }
                    }

                    if let error = chromecast.lastError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(Theme.gold)
                            .listRowBackground(Theme.ink2)
                    }
                }

                Section(L10n.text("AirPlay & Bluetooth")) {
                    HStack(spacing: 12) {
                        Image(systemName: "airplayaudio")
                            .font(.title3)
                            .foregroundStyle(Theme.text)
                            .frame(width: 28)
                        Text(L10n.text("AirPlay & Bluetooth"))
                            .font(.body)
                            .foregroundStyle(Theme.text)
                        Spacer()
                        AirPlayButton()
                            .frame(width: 44, height: 44)
                            .accessibilityLabel(L10n.text("AirPlay"))
                            .accessibilityIdentifier("nowPlaying.airplay")
                    }
                    .listRowBackground(Theme.ink2)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ink.ignoresSafeArea())
            .navigationTitle(L10n.text("Connect to a device"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("Done"), action: close)
                        .accessibilityIdentifier("devices.close")
                }
            }
        }
        .ephyrioTheme()
    }
}

/// System route picker (AirPlay and Bluetooth outputs).
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor(Theme.text)
        picker.activeTintColor = UIColor(Theme.accent)
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
