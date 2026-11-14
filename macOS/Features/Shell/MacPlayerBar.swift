import SwiftUI
import JellyCore

struct MacPlayerBar: View {
    let player: PlayerEngine
    @State private var showsQueue = false

    var body: some View {
        HStack(spacing: 24) {
            HStack(spacing: 12) {
                ArtworkView(image: player.currentTrack?.image, cornerRadius: 7, pixelWidth: 180)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 5) {
                    Text(player.currentTrack?.title ?? "Nothing playing")
                        .font(.headline).lineLimit(1).accessibilityIdentifier("mac.player.title")
                        .accessibilityLabel(player.currentTrack?.title ?? "Nothing playing")
                    Text(player.currentTrack?.artistName ?? "Choose music to start listening")
                        .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    if player.currentTrack != nil {
                        Text(player.isBuffering ? "Buffering…" : player.isPlaying ? "Playing" : "Paused")
                            .font(.caption2).foregroundStyle(Theme.muted).accessibilityIdentifier("mac.player.state")
                    }
                }
                .help(player.currentTrack.map { "\($0.title) — \($0.artistName)" } ?? "Nothing playing")
            }.frame(minWidth: 180, idealWidth: 240, maxWidth: 280, alignment: .leading)

            VStack(spacing: 8) {
                HStack(spacing: 22) {
                    control("Shuffle", symbol: "shuffle", active: player.isShuffled) { player.setShuffle(!player.isShuffled) }
                    control("Previous", symbol: "backward.end.fill") { player.previous() }
                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3).frame(width: 34, height: 30)
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    .accessibilityIdentifier("mac.player.playPause")
                    .disabled(player.currentTrack == nil)
                    control("Next", symbol: "forward.end.fill") { player.next() }
                        .disabled(player.queueState.indexAfterCurrent(automatic: false) == nil)
                    control("Repeat", symbol: player.repeatMode == .one ? "repeat.1" : "repeat",
                            active: player.repeatMode != .off, value: player.repeatMode.rawValue) {
                        player.setRepeat(player.repeatMode.cycled)
                    }
                }
                MacScrubber(player: player).id(player.playSessionID)
            }.frame(minWidth: 300, maxWidth: 500).layoutPriority(1)

            HStack(spacing: 12) {
                Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(Theme.muted).accessibilityHidden(true)
                Slider(value: Binding(get: { player.volume }, set: { player.setVolume($0) }), in: 0...1)
                    .accessibilityLabel("Volume")
                    .accessibilityValue("\(Int(player.volume * 100)) percent")
                    .accessibilityIdentifier("mac.player.volume")
                Button { showsQueue.toggle() } label: { Image(systemName: "list.bullet") }
                    .buttonStyle(.borderless).help("Show queue")
                    .accessibilityLabel("Queue")
                    .accessibilityValue(showsQueue ? "Shown" : "Hidden")
                    .accessibilityIdentifier("mac.player.queue")
                    .popover(isPresented: $showsQueue, arrowEdge: .top) { MacQueueSummary(player: player) }
            }.frame(width: 160)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(height: 112)
        .frame(maxWidth: .infinity)
        .background(Theme.ink2)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func control(_ title: String, symbol: String, active: Bool = false, value: String? = nil,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 20, height: 24) }
            .buttonStyle(.borderless).foregroundStyle(active ? Theme.gold : Theme.text)
            .help(title).accessibilityLabel(title)
            .accessibilityValue(value ?? (active ? "On" : "Off"))
            .accessibilityIdentifier("mac.player.\(title.lowercased())")
            .disabled(player.currentTrack == nil)
    }
}

private struct MacScrubber: View {
    let player: PlayerEngine
    @State private var value = 0.0
    @State private var isDragging = false
    @State private var dragSession: String?

    var body: some View {
        HStack(spacing: 8) {
            Text(clock(player.elapsed)).frame(width: 42, alignment: .trailing)
                .accessibilityIdentifier("mac.player.elapsed")
            Slider(value: $value, in: 0...max(player.duration, 1)) { editing in
                isDragging = editing
                if editing { dragSession = player.playSessionID }
                else if dragSession == player.playSessionID { seek(value) }
            }
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(clock(player.elapsed)) of \(clock(player.duration))")
            .accessibilityIdentifier("mac.player.position")
            .disabled(player.currentTrack == nil || player.duration <= 0)
            Text(clock(player.duration)).frame(width: 42, alignment: .leading).accessibilityHidden(true)
        }
        .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
        .onAppear { value = player.elapsed }
        .onChange(of: player.elapsed) { _, now in if !isDragging { value = now } }
        .onChange(of: value) { _, now in
            // Keyboard/accessibility changes do not have a mouse-up callback.
            if !isDragging, abs(now - player.elapsed) > 0.01 { seek(now) }
        }
    }

    private func seek(_ position: Double) {
        let session = player.playSessionID
        Task {
            guard player.playSessionID == session else { return }
            await player.seek(to: position)
        }
    }
    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds.isFinite ? max(seconds, 0) : 0).formatted(.time(pattern: .minuteSecond))
    }
}

/// P8.1 exposes the queue without editing it. The full inspector is P8.3.
private struct MacQueueSummary: View {
    let player: PlayerEngine
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Queue (\(player.queueItems.count))").font(.headline).accessibilityIdentifier("mac.queue.title")
            if player.queueItems.isEmpty { Text("The queue is empty.").foregroundStyle(Theme.muted) }
            else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(player.queueItems) { entry in
                            HStack(spacing: 12) {
                                ArtworkView(image: entry.track.image).frame(width: 36, height: 36)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.track.title).lineLimit(1)
                                    Text(entry.track.artistName).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                if let index = player.currentIndex, player.queueItems.indices.contains(index),
                                   player.queueItems[index].id == entry.id {
                                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                }.frame(maxHeight: 300)
            }
        }.padding(20).frame(width: 330).jellyBeatTheme()
    }
}
