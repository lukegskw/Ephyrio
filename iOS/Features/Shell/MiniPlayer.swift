import SwiftUI
import JellyCore

/// Transport for the shared engine. Tapping the artwork or the title opens the full Now Playing screen.
struct MiniPlayer: View {
    let player: PlayerEngine
    var onOpen: () -> Void = {}

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                    ArtworkView(image: track.image, cornerRadius: 8, pixelWidth: 160)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .accessibilityIdentifier("miniPlayer.title")
                        Text(player.error == nil ? track.artistName : "Playback unavailable. Tap play to retry.")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                    // A gesture, not a Button: a Button would merge the title into one element and hide it from tests and
                    // from VoiceOver as a separate line.
                    .onTapGesture(perform: onOpen)
                    Button { player.togglePlayPause() } label: {
                        Group {
                            if player.isBuffering && player.isPlaying { ProgressView().tint(Theme.text) }
                            else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    .accessibilityIdentifier("miniPlayer.playPause")
                    Button { player.next() } label: {
                        Image(systemName: "forward.end.fill")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Next track")
                    .accessibilityIdentifier("miniPlayer.next")
                    .disabled(player.queueState.indexAfterCurrent(automatic: false) == nil)
                }
                .font(.title3)
                .buttonStyle(.plain)
                .foregroundStyle(Theme.text)
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .padding(.vertical, 8)
                ProgressView(value: progress)
                    .tint(Theme.accent)
                    .padding(.horizontal, 12)
                    .accessibilityLabel("Playback progress")
                    .accessibilityValue("\(clock(player.elapsed)) of \(clock(player.duration))")
                    .padding(.bottom, 2)
            }
            .background(Theme.ink3, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line, lineWidth: 1) }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open Now Playing", onOpen)
            .accessibilityIdentifier("miniPlayer")
        }
    }

    private var progress: Double {
        guard player.duration.isFinite, player.duration > 0, player.elapsed.isFinite else { return 0 }
        return min(max(player.elapsed / player.duration, 0), 1)
    }

    private func clock(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.isFinite ? max(seconds, 0) : 0).formatted(.time(pattern: .minuteSecond))
    }
}

#if DEBUG
#Preview("Mini-player") {
    MiniPlayer(player: ShellPreview.player(queued: true))
        .padding()
        .environment(\.artworkStore, ComponentPreviewData.artwork)
        .jellyBeatTheme()
}
#endif
