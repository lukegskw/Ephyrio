import AVKit
import SwiftUI
import UIKit
import JellyCore

/// Unified Spotify-style device picker combining This iPhone/iPad, Chromecast devices, and AirPlay & Bluetooth.
struct DevicesSheetView: View {
    private static let deviceRowMinHeight: CGFloat = 64

    let chromecast: ChromecastService
    let player: PlayerEngine
    let isOnline: Bool
    var remoteSessions: RemoteSessionController? = nil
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
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Theme.ink2)
                    .accessibilityIdentifier("devices.local")
                }

                Section(L10n.text("Chromecast")) {
                    if !isOnline {
                        Label(L10n.text("Connect to Wi-Fi to cast from your Jellyfin server."), systemImage: "wifi.slash")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                            .listRowInsets(EdgeInsets())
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
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                        .listRowInsets(EdgeInsets())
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
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .disabled(!isOnline && !isSelected)
                            .listRowInsets(EdgeInsets())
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
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Theme.ink2)

                                Button(role: .destructive) {
                                    chromecast.disconnect()
                                } label: {
                                    Text(L10n.text("Disconnect"))
                                        .padding(.horizontal, 16)
                                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .listRowInsets(EdgeInsets())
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

                Section(L10n.text("Jellyfin devices")) {
                    if let remoteSessions {
                        if remoteSessions.isLoading && remoteSessions.sessions.isEmpty {
                            ProgressView()
                                .tint(Theme.text)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Theme.ink2)
                                .accessibilityIdentifier("devices.jellyfin.loading")
                        } else if remoteSessions.sessions.isEmpty {
                            Text(L10n.text("No other Jellyfin devices active"))
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Theme.ink2)
                                .accessibilityIdentifier("devices.jellyfin.empty")
                        } else {
                            ForEach(remoteSessions.sessions) { session in
                                jellyfinDeviceButton(session, controller: remoteSessions)
                                if remoteSessions.activeSessionID == session.id || session.nowPlayingTitle != nil {
                                    jellyfinTransportRow(session, controller: remoteSessions)
                                }
                            }
                        }

                        if let error = remoteSessions.lastError {
                            Text(L10n.key(error))
                                .font(.caption)
                                .foregroundStyle(Theme.gold)
                                .listRowBackground(Theme.ink2)
                                .accessibilityIdentifier("devices.jellyfin.error")
                        }

                        Button {
                            Task { await remoteSessions.refresh() }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.title3)
                                    .foregroundStyle(Theme.text)
                                    .frame(width: 28)
                                Text(L10n.text("Refresh"))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.text)
                                Spacer()
                                if remoteSessions.isLoading {
                                    ProgressView().tint(Theme.text)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .disabled(!isOnline || remoteSessions.isLoading)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Theme.ink2)
                        .accessibilityIdentifier("devices.jellyfin.refresh")
                    } else {
                        Text(L10n.text("No other Jellyfin devices active"))
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Theme.ink2)
                            .accessibilityIdentifier("devices.jellyfin.empty")
                    }
                }

                Section(L10n.text("AirPlay & Bluetooth")) {
                    HStack(spacing: 12) {
                        Image(systemName: "airplayaudio")
                            .font(.title3)
                            .foregroundStyle(Theme.text)
                            .frame(width: 28)
                        Text(L10n.text("AirPlay & Bluetooth"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
                    .contentShape(Rectangle())
                    .overlay {
                        AirPlayFullRowOverlay()
                            .accessibilityLabel(L10n.text("AirPlay & Bluetooth"))
                            .accessibilityIdentifier("nowPlaying.airplay")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Theme.ink2)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ink.ignoresSafeArea())
            .task {
                if isOnline {
                    await remoteSessions?.refresh()
                }
            }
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

    private func jellyfinDeviceButton(_ session: RemoteSession, controller: RemoteSessionController) -> some View {
        let isActive = controller.activeSessionID == session.id
        let canHandoff = !player.queue.isEmpty && isOnline && !session.id.isEmpty
        return Button {
            Task { _ = await controller.handoff(to: session, from: player) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: deviceSymbol(for: session))
                    .font(.title3)
                    .foregroundStyle(isActive ? Theme.accent : Theme.text)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.deviceName.isEmpty ? session.clientName : session.deviceName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isActive ? Theme.accent : Theme.text)
                    let subtitle = sessionSubtitle(session)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text(L10n.text("Send"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(canHandoff ? Theme.accent : Theme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: Self.deviceRowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canHandoff)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Theme.ink2)
        .accessibilityIdentifier("devices.jellyfin.\(session.id)")
    }

    private func jellyfinTransportRow(_ session: RemoteSession, controller: RemoteSessionController) -> some View {
        HStack(spacing: 0) {
            jellyfinTransportButton("backward.fill", label: L10n.text("Previous"), id: "devices.jellyfin.previous.\(session.id)") {
                Task { _ = await controller.send(.previousTrack, to: session) }
            }
            jellyfinTransportButton("playpause.fill", label: L10n.text("Play/Pause"), id: "devices.jellyfin.playPause.\(session.id)") {
                Task { _ = await controller.send(.playPause, to: session) }
            }
            jellyfinTransportButton("forward.fill", label: L10n.text("Next"), id: "devices.jellyfin.next.\(session.id)") {
                Task { _ = await controller.send(.nextTrack, to: session) }
            }
            jellyfinTransportButton("stop.fill", label: L10n.text("Stop"), id: "devices.jellyfin.stop.\(session.id)") {
                Task { _ = await controller.send(.stop, to: session) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Theme.ink2)
    }

    private func jellyfinTransportButton(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func deviceSymbol(for session: RemoteSession) -> String {
        let descriptor = session.deviceName + " " + session.clientName
        if descriptor.localizedCaseInsensitiveContains("tv") { return "appletv" }
        if descriptor.localizedCaseInsensitiveContains("mac") { return "desktopcomputer" }
        return "hifispeaker"
    }

    private func sessionSubtitle(_ session: RemoteSession) -> String {
        var parts: [String] = []
        if !session.clientName.isEmpty { parts.append(session.clientName) }
        if let title = session.nowPlayingTitle, !title.isEmpty { parts.append(title) }
        return parts.joined(separator: " · ")
    }
}

/// Invisible full-row overlay routing any tap across the entire AirPlay card to the native `AVRoutePickerView`.
private struct AirPlayFullRowOverlay: UIViewRepresentable {
    func makeUIView(context: Context) -> FullRowRoutePickerContainer {
        FullRowRoutePickerContainer()
    }

    func updateUIView(_ view: FullRowRoutePickerContainer, context: Context) {}
}

private final class FullRowRoutePickerContainer: UIView {
    private let picker = AVRoutePickerView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        picker.prioritizesVideoDevices = false
        // Keep the system control hit-testable while displaying the unified SwiftUI row underneath.
        picker.alpha = 0.02
        addSubview(picker)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picker.frame = bounds
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, bounds.contains(point) else {
            return nil
        }
        if let button = Self.firstButton(in: picker) {
            return button
        }
        return picker.hitTest(convert(point, to: picker), with: event) ?? picker
    }

    private static func firstButton(in view: UIView) -> UIButton? {
        if let button = view as? UIButton {
            return button
        }
        for subview in view.subviews {
            if let found = firstButton(in: subview) {
                return found
            }
        }
        return nil
    }
}
