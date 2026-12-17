import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Root Watch experience with Now Playing, Up Next queue, and quick Browse shortcuts.
struct WatchRootView: View {
    private enum WatchTab: Hashable { case nowPlaying, queue, browse }

    let client: WatchSessionClient
    @State private var tab: WatchTab = Self.initialTab()

    private static func initialTab() -> WatchTab {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--store-capture"),
           let idx = args.firstIndex(of: "--store-scene"),
           args.indices.contains(idx + 1) {
            switch args[idx + 1] {
            case "queue": return .queue
            case "browse": return .browse
            default: return .nowPlaying
            }
        }
        #endif
        return .nowPlaying
    }

    var body: some View {
        Group {
            if !client.state.playback.isSignedIn {
                signedOutView
            } else {
                TabView(selection: $tab) {
                    WatchNowPlayingView(client: client)
                        .tag(WatchTab.nowPlaying)
                    WatchQueueView(client: client) {
                        tab = .nowPlaying
                    }
                    .tag(WatchTab.queue)
                    WatchBrowseView(client: client) {
                        tab = .nowPlaying
                    }
                    .tag(WatchTab.browse)
                }
                .tabViewStyle(.page)
            }
        }
        .tint(WatchTheme.accent)
        .foregroundStyle(WatchTheme.text)
    }

    private var signedOutView: some View {
        VStack(spacing: 12) {
            Image(systemName: "iphone")
                .font(.title2)
                .foregroundStyle(WatchTheme.accent)
                .accessibilityHidden(true)
            Text("Open Ephyrio on iPhone to sign in.")
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(WatchTheme.text)
            Button("Refresh") {
                client.send(.requestRefresh)
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchTheme.accent)
            .foregroundStyle(WatchTheme.onAccent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WatchTheme.ink.ignoresSafeArea())
    }
}

private struct WatchNowPlayingView: View {
    let client: WatchSessionClient

    @State private var crownVolume: Double = 1.0
    @State private var showsVolumeIndicator = false
    @State private var hideVolumeTask: Task<Void, Never>?

    var body: some View {
        let playback = client.state.playback
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = displayedElapsed(playback: playback, now: context.date)
            ZStack {
                backdrop(artworkData: playback.artworkData)
                if playback.trackID == nil {
                    emptyView
                } else {
                    VStack(spacing: 8) {
                        if !client.isReachable {
                            Label("iPhone not reachable", systemImage: "iphone.slash")
                                .font(.caption2)
                                .foregroundStyle(WatchTheme.gold)
                                .lineLimit(1)
                        } else if let castName = playback.castDeviceName {
                            HStack(spacing: 4) {
                                Image(systemName: "tv.and.mediabox")
                                Text("Casting to \(castName)")
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WatchTheme.accent)
                            .lineLimit(1)
                        }

                        VStack(spacing: 2) {
                            Text(playback.title ?? "")
                                .font(.headline)
                                .foregroundStyle(WatchTheme.text)
                                .lineLimit(1)
                            Text(playback.artist ?? "")
                                .font(.caption)
                                .foregroundStyle(WatchTheme.text.opacity(0.82))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .shadow(color: .black.opacity(0.65), radius: 2, y: 1)

                        ProgressView(value: min(elapsed, max(playback.duration, 1)), total: max(playback.duration, 1))
                            .tint(WatchTheme.accent)
                            .padding(.horizontal, 8)

                        HStack(spacing: 12) {
                            Button {
                                client.send(.previous)
                            } label: {
                                Image(systemName: "backward.fill")
                                    .font(.title3)
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Previous track")

                            Button {
                                client.send(.togglePlayPause)
                            } label: {
                                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(WatchTheme.onAccent)
                                    .frame(width: 48, height: 48)
                                    .background(WatchTheme.accent, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")

                            Button {
                                client.send(.next)
                            } label: {
                                Image(systemName: "forward.fill")
                                    .font(.title3)
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Next track")
                        }
                        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)

                        HStack(spacing: 18) {
                            Button {
                                client.send(.setShuffle(!playback.isShuffled))
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(playback.isShuffled ? WatchTheme.accent : WatchTheme.text.opacity(0.78))
                                    .frame(width: 32, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Shuffle")

                            Button {
                                client.send(.toggleFavorite)
                            } label: {
                                Image(systemName: playback.isFavorite ? "heart.fill" : "heart")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(playback.isFavorite ? WatchTheme.gold : WatchTheme.text.opacity(0.78))
                                    .frame(width: 32, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(playback.isFavorite ? "Remove from favorites" : "Add to favorites")

                            Button {
                                client.send(.cycleRepeat)
                            } label: {
                                Image(systemName: playback.repeatMode == .one ? "repeat.1" : "repeat")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(playback.repeatMode == .off ? WatchTheme.text.opacity(0.78) : WatchTheme.accent)
                                    .frame(width: 32, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Repeat")
                        }
                        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)

                        if showsVolumeIndicator {
                            HStack(spacing: 4) {
                                Image(systemName: "speaker.wave.2.fill")
                                Text(verbatim: "\(Int((crownVolume * 100).rounded()))%")
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(WatchTheme.accent)
                            .accessibilityLabel("Volume")
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }
        }
        .focusable()
        .digitalCrownRotation(
            $crownVolume,
            from: 0,
            through: 1,
            by: 0.05,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onChange(of: client.volume, initial: true) { _, newVolume in
            if abs(crownVolume - newVolume) > 0.02 {
                crownVolume = newVolume
            }
        }
        .onChange(of: crownVolume) { _, newValue in
            guard abs(newValue - client.volume) > 0.005 else { return }
            client.setVolumeDebounced(newValue)
            showsVolumeIndicator = true
            hideVolumeTask?.cancel()
            hideVolumeTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled {
                    showsVolumeIndicator = false
                }
            }
        }
    }

    @ViewBuilder
    private func backdrop(artworkData: Data?) -> some View {
        ZStack {
            WatchTheme.ink.ignoresSafeArea()
            #if canImport(UIKit)
            if let artworkData, let uiImage = UIImage(data: artworkData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .ignoresSafeArea()
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.72),
                        Color.black.opacity(0.58),
                        Color.black.opacity(0.84),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
            #endif
        }
        .accessibilityHidden(true)
    }

    private var emptyView: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note")
                .font(.title2)
                .foregroundStyle(WatchTheme.accent)
                .accessibilityHidden(true)
            Text("Nothing playing")
                .font(.headline)
            Text("Pick a song in Browse or on iPhone.")
                .font(.caption2)
                .foregroundStyle(WatchTheme.muted)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    private func displayedElapsed(playback: WatchPlaybackSnapshot, now: Date) -> TimeInterval {
        guard playback.isPlaying else { return playback.elapsed }
        let delta = max(0, now.timeIntervalSince(client.state.updatedAt))
        return min(max(playback.duration, playback.elapsed), playback.elapsed + delta)
    }
}

private struct WatchQueueView: View {
    let client: WatchSessionClient
    let didSelectItem: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if client.state.playback.queue.isEmpty {
                    Text("Nothing playing")
                        .font(.footnote)
                        .foregroundStyle(WatchTheme.muted)
                } else {
                    ForEach(client.state.playback.queue) { entry in
                        let isCurrent = entry.id == client.state.playback.currentQueueID
                        Button {
                            client.send(.jumpToQueueItem(entry.id))
                            didSelectItem()
                        } label: {
                            HStack(spacing: 8) {
                                if isCurrent {
                                    Image(systemName: "waveform")
                                        .font(.caption)
                                        .foregroundStyle(WatchTheme.accent)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.title)
                                        .font(.footnote.weight(isCurrent ? .bold : .regular))
                                        .foregroundStyle(isCurrent ? WatchTheme.accent : WatchTheme.text)
                                        .lineLimit(1)
                                    Text(entry.artist)
                                        .font(.caption2)
                                        .foregroundStyle(WatchTheme.muted)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Up Next")
            .background(WatchTheme.ink)
        }
    }
}

private struct WatchBrowseView: View {
    let client: WatchSessionClient
    let didStartPlayback: () -> Void

    var body: some View {
        let browse = client.state.browse
        NavigationStack {
            List {
                if browse.recentlyPlayed.isEmpty && browse.favorites.isEmpty && browse.playlists.isEmpty {
                    Button("Refresh") {
                        client.send(.requestRefresh)
                    }
                    .foregroundStyle(WatchTheme.accent)
                } else {
                    if !browse.recentlyPlayed.isEmpty {
                        Section("Recently played") {
                            ForEach(browse.recentlyPlayed) { item in
                                row(item: item)
                            }
                        }
                    }
                    if !browse.favorites.isEmpty {
                        Section("Favorites") {
                            ForEach(browse.favorites) { item in
                                row(item: item)
                            }
                        }
                    }
                    if !browse.playlists.isEmpty {
                        Section("Playlists") {
                            ForEach(browse.playlists) { item in
                                row(item: item)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Browse")
            .background(WatchTheme.ink)
        }
    }

    private func row(item: WatchBrowseItem) -> some View {
        Button {
            switch item.kind {
            case .track:
                client.send(.playTrack(item.id))
            case .playlist:
                client.send(.playPlaylist(item.id))
            }
            didStartPlayback()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(WatchTheme.text)
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption2)
                        .foregroundStyle(WatchTheme.muted)
                        .lineLimit(1)
                }
            }
        }
    }
}
