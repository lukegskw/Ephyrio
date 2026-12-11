import SwiftUI
import JellyCore

/// Transport for the shared engine. Tapping the artwork or the title opens the full Now Playing screen.
struct MiniPlayer: View {
    let player: PlayerEngine
    var castDeviceName: String? = nil
    var onOpen: () -> Void = {}
    /// Called after the user swiped the player away to the left or the right (the shell stops the music).
    var onDismiss: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat = 0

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
                        Text(player.error == nil ? track.artistName : L10n.text("Playback unavailable. Tap play to retry."))
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                        if let castDeviceName {
                            Label(L10n.text("Casting to \(castDeviceName)"), systemImage: "tv.and.mediabox")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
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
                    .accessibilityLabel(player.isPlaying ? L10n.text("Pause") : L10n.text("Play"))
                    .accessibilityIdentifier("miniPlayer.playPause")
                    Button { player.next() } label: {
                        Image(systemName: "forward.end.fill")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.text("Next track"))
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
                    .accessibilityLabel(L10n.text("Playback progress"))
                    .accessibilityValue(L10n.text("\(clock(player.elapsed)) of \(clock(player.duration))"))
                    .padding(.bottom, 2)
            }
            .background(Theme.ink3, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line, lineWidth: 1) }
            .offset(x: dragX)
            .opacity(1 - min(abs(dragX) / 320, 0.6))
            // High priority: a swipe that starts on the play or next button must dismiss the player, not press the
            // button. A plain tap has no movement, so it still reaches the buttons and the tap that opens the player.
            .highPriorityGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        if abs(value.translation.width) > abs(value.translation.height) { dragX = value.translation.width }
                    }
                    .onEnded { value in
                        if SwipeDismiss.shouldDismiss(translation: value.translation, predictedEnd: value.predictedEndTranslation) {
                            dismiss(toward: value.translation.width < 0 ? -1 : 1)
                        } else {
                            withAnimation(.snappy) { dragX = 0 }
                        }
                    }
            )
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: L10n.text("Open Now Playing"), onOpen)
            .accessibilityAction(named: L10n.text("Stop and close player")) { onDismiss() }
            .accessibilityIdentifier("miniPlayer")
        }
    }

    /// Slides the player off the side it was swiped to, then tells the shell to take it away.
    private func dismiss(toward direction: CGFloat) {
        if reduceMotion { onDismiss(); return }
        withAnimation(.easeIn(duration: 0.18)) { dragX = direction * 500 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            onDismiss()
            dragX = 0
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
        .ephyrioTheme()
}
#endif
