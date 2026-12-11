import SwiftUI
import JellyCore

struct MacPlayerBar: View {
    let player: PlayerEngine
    @Binding var showsQueue: Bool
    @Binding var showsLyrics: Bool
    var workspace: MacWorkspace? = nil
    let expand: (() -> Void)?

    var body: some View {
        HStack(spacing: 24) {
            HStack(spacing: 12) {
                if let expand {
                    Button(action: expand) { cover }
                        .buttonStyle(.plain).help(L10n.text("Expand Now Playing"))
                        .accessibilityLabel(L10n.text("Expand Now Playing"))
                        .accessibilityIdentifier("mac.player.expand")
                } else { cover }
                VStack(alignment: .leading, spacing: 5) {
                    Text(player.currentTrack?.title ?? L10n.text("Nothing playing"))
                        .font(.headline).lineLimit(1).accessibilityIdentifier("mac.player.title")
                        .accessibilityLabel(player.currentTrack?.title ?? L10n.text("Nothing playing"))
                    Text(player.currentTrack?.artistName ?? L10n.text("Choose music to start listening"))
                        .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    if player.currentTrack != nil {
                        Text(player.isBuffering ? L10n.text("Buffering…") : player.isPlaying ? L10n.text("Playing") : L10n.text("Paused"))
                            .font(.caption2).foregroundStyle(Theme.muted).accessibilityIdentifier("mac.player.state")
                    }
                }
                .help(player.currentTrack.map { L10n.text("\($0.title) — \($0.artistName)") } ?? L10n.text("Nothing playing"))
            }.frame(minWidth: 180, idealWidth: 240, maxWidth: 280, alignment: .leading)

            VStack(spacing: 8) {
                HStack(spacing: 22) {
                    control(L10n.text("Shuffle"), symbol: "shuffle", active: player.isShuffled) { player.setShuffle(!player.isShuffled) }
                    control(L10n.text("Previous"), symbol: "backward.end.fill") { player.previous() }
                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3).frame(width: 34, height: 30)
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .accessibilityLabel(player.isPlaying ? L10n.text("Pause") : L10n.text("Play"))
                    .accessibilityIdentifier("mac.player.playPause")
                    .disabled(player.currentTrack == nil)
                    control(L10n.text("Next"), symbol: "forward.end.fill") { player.next() }
                        .disabled(player.queueState.indexAfterCurrent(automatic: false) == nil)
                    control(L10n.text("Repeat"), symbol: player.repeatMode == .one ? "repeat.1" : "repeat",
                            active: player.repeatMode != .off, value: L10n.key(player.repeatMode.rawValue.capitalized)) {
                        player.setRepeat(player.repeatMode.cycled)
                    }
                }
                MacScrubber(player: player).id(player.playSessionID)
            }.frame(minWidth: 300, maxWidth: 500).layoutPriority(1)

            HStack(spacing: 12) {
                Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(Theme.muted).accessibilityHidden(true)
                Slider(value: Binding(get: { player.volume }, set: { player.setVolume($0) }), in: 0...1)
                    .accessibilityLabel(L10n.text("Volume"))
                    .accessibilityValue(L10n.text("\(Int(player.volume * 100)) percent"))
                    .accessibilityIdentifier("mac.player.volume")
                Button { showsLyrics.toggle() } label: {
                    Image(systemName: showsLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .foregroundStyle(showsLyrics ? Theme.accent : Theme.text)
                }
                    .buttonStyle(.borderless).help(L10n.text("Lyrics"))
                    .accessibilityLabel(L10n.text("Lyrics"))
                    .accessibilityValue(showsLyrics ? L10n.text("Shown") : L10n.text("Hidden"))
                    .accessibilityIdentifier("mac.player.lyrics")
                Button { showsQueue.toggle() } label: {
                    Image(systemName: "list.bullet")
                        .foregroundStyle(showsQueue ? Theme.accent : Theme.text)
                }
                    .buttonStyle(.borderless).help(L10n.text("Show queue"))
                    .accessibilityLabel(L10n.text("Queue"))
                    .accessibilityValue(showsQueue ? L10n.text("Shown") : L10n.text("Hidden"))
                    .accessibilityIdentifier("mac.player.queue")
                    .dropDestination(for: MacMusicTransfer.self) { values, _ in workspace?.dropIntoQueue(values, before: nil) ?? false }
            }.frame(width: 196)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(height: 112)
        .frame(maxWidth: .infinity)
        .background(Theme.ink2)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var cover: some View {
        ArtworkView(image: player.currentTrack?.image, cornerRadius: 7, pixelWidth: 180)
            .frame(width: 56, height: 56)
    }

    private func control(_ title: String, symbol: String, active: Bool = false, value: String? = nil,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 20, height: 24) }
            .buttonStyle(.borderless).foregroundStyle(active ? Theme.gold : Theme.text)
            .help(title).accessibilityLabel(title)
            .accessibilityValue(value ?? (active ? L10n.text("On") : L10n.text("Off")))
            .accessibilityIdentifier("mac.player.\(symbol == "shuffle" ? "shuffle" : symbol == "backward.end.fill" ? "previous" : symbol == "forward.end.fill" ? "next" : "repeat")")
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
            .accessibilityLabel(L10n.text("Playback position"))
            .accessibilityValue(L10n.text("\(clock(player.elapsed)) of \(clock(player.duration))"))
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
