import SwiftUI
import JellyCore

struct TVNowPlayingView: View {
    let context: TVContext
    @State private var showsQueue: Bool = {
        #if DEBUG
        return StoreCaptureMode.isActive && StoreCaptureMode.scene == "queue"
        #else
        return false
        #endif
    }()
    @State private var favoritePending = false
    @State private var favoriteFailed = false
    @FocusState private var focus: Control?
    private enum Control: Hashable { case play, timeline, queue }
    private var player: PlayerEngine { context.player }

    var body: some View {
        Group {
            if let track = player.currentTrack {
                ZStack {
                    ArtworkView(image: track.image, cornerRadius: 0).blur(radius: 65).opacity(0.22)
                        .ignoresSafeArea().accessibilityHidden(true)
                    HStack(spacing: 80) {
                        ArtworkView(image: track.image, cornerRadius: 24, pixelWidth: 1200)
                            .frame(width: 480, height: 480)
                        VStack(alignment: .leading, spacing: 24) {
                            Text(track.title).font(.largeTitle.bold()).lineLimit(2).accessibilityIdentifier("tv.player.title")
                            Text(track.artistName).font(.title2).foregroundStyle(Theme.muted)
                            if let album = track.album { Text(album.name).foregroundStyle(Theme.muted) }
                            HStack(spacing: 24) {
                                transport(L10n.text("Shuffle"), symbol: "shuffle", active: player.isShuffled) { player.setShuffle(!player.isShuffled) }
                                transport(L10n.text("Previous"), symbol: "backward.fill") { player.previous() }
                                transport(player.isPlaying ? L10n.text("Pause") : L10n.text("Play"), symbol: player.isPlaying ? "pause.fill" : "play.fill") {
                                    player.togglePlayPause()
                                }.focused($focus, equals: .play).accessibilityIdentifier("tv.player.playPause")
                                transport(L10n.text("Next"), symbol: "forward.fill") { player.next() }
                                    .disabled(player.queueState.indexAfterCurrent(automatic: false) == nil)
                                transport(L10n.text("Repeat: \(L10n.key(player.repeatMode.rawValue.capitalized))"), symbol: player.repeatMode == .one ? "repeat.1" : "repeat",
                                          active: player.repeatMode != .off) { player.setRepeat(player.repeatMode.cycled) }
                            }
                            Button { } label: {
                                VStack(spacing: 12) {
                                    ProgressView(value: progress).progressViewStyle(.linear)
                                        .tint(focus == .timeline ? Theme.onAccent : Theme.accent).frame(height: 8)
                                    HStack {
                                        Text(clock(player.elapsed))
                                        Spacer()
                                        Text("−" + clock(max(player.duration - player.elapsed, 0)))
                                    }.font(.caption.monospacedDigit())
                                }
                                .foregroundStyle(focus == .timeline ? Theme.onAccent : Theme.text)
                                .padding(24).frame(minHeight: 112)
                                .background(focus == .timeline ? Theme.accent : Theme.ink3,
                                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(focus == .timeline ? Theme.text.opacity(0.28) : Theme.line, lineWidth: focus == .timeline ? 2 : 1.5)
                                }
                                .scaleEffect(focus == .timeline ? 1.02 : 1.0)
                                .shadow(color: focus == .timeline ? Theme.accent.opacity(0.35) : .clear, radius: 14, y: 6)
                                .animation(.easeOut(duration: 0.14), value: focus == .timeline)
                            }
                            // Custom ButtonStyle suppresses both tvOS's capsule clipping and .plain's white focus plate.
                            .buttonStyle(TVTimelineButtonStyle())
                            .focused($focus, equals: .timeline)
                            .accessibilityLabel(L10n.text("Playback position: \(clock(player.elapsed))"))
                            .accessibilityHint(L10n.text("Left or right to seek 10 seconds"))
                            .accessibilityIdentifier("tv.player.position")
                            .onMoveCommand { direction in
                                switch direction {
                                case .left: seek(by: -10)
                                case .right: seek(by: 10)
                                case .up: focus = .play
                                case .down: focus = .queue
                                default: break
                                }
                            }
                            HStack(spacing: 30) {
                                Button(L10n.text("Queue (\(player.queueItems.count))"), systemImage: "list.bullet") { showsQueue = true }
                                    .jellySecondaryButton()
                                    .focused($focus, equals: .queue).accessibilityIdentifier("tv.player.queue")
                                Button(track.isFavorite ? L10n.text("Unfavorite") : L10n.text("Favorite"), systemImage: track.isFavorite ? "heart.fill" : "heart") {
                                    favoritePending = true
                                    Task {
                                        defer { favoritePending = false }
                                        favoriteFailed = !(await context.favorite(track.id, !track.isFavorite))
                                    }
                                }
                                .buttonStyle(EphyrioFocusButtonStyle(emphasis: .standard, isActive: track.isFavorite, activeForeground: Theme.gold))
                                .disabled(favoritePending)
                            }
                            if player.isBuffering {
                                Text(L10n.text("Buffering…")).font(.caption).foregroundStyle(Theme.muted)
                            }
                            if let error = player.error { Text(L10n.key(UserFacingError.message(error))).font(.caption).foregroundStyle(Theme.gold) }
                        }.frame(maxWidth: 950, alignment: .leading)
                    }.padding(.horizontal, 90).padding(.vertical, 30)
                }
            } else {
                ContentUnavailableView(L10n.text("Nothing playing"), systemImage: "music.note",
                                       description: Text(L10n.text("Choose music from Home, Library or Search.")))
            }
        }
        .sheet(isPresented: $showsQueue) { TVQueueView(player: player) }
        .task(id: player.currentTrack?.id) {
            if let id = player.currentTrack?.id { await context.refreshFavorite(id) }
        }
        .alert(L10n.text("Couldn't update favorite. Check your connection and retry."), isPresented: $favoriteFailed) { Button(L10n.text("OK"), role: .cancel) {} }
    }

    private var progress: Double {
        guard player.duration.isFinite, player.duration > 0 else { return 0 }
        return min(max(player.elapsed / player.duration, 0), 1)
    }
    private func seek(by seconds: TimeInterval) { Task { await player.seek(to: max(player.elapsed + seconds, 0)) } }
    private func clock(_ seconds: TimeInterval) -> String {
        let value = seconds.isFinite ? Int(max(seconds, 0)) : 0
        return String(format: "%d:%02d", value / 60, value % 60)
    }
    private func transport(_ title: String, symbol: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .semibold))
        }
            .jellyIconButton(isActive: active)
            .accessibilityLabel(title)
            .accessibilityValue(active ? L10n.text("On") : L10n.text("Off"))
    }
}

private struct TVTimelineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

private struct TVQueueView: View {
    let player: PlayerEngine
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(player.queueItems) { entry in
                        let isCurrent = player.currentIndex.flatMap { player.queueItems.indices.contains($0) ? player.queueItems[$0].id : nil } == entry.id
                        Button {
                            guard let index = player.queueItems.firstIndex(where: { $0.id == entry.id }) else { return }
                            player.jump(to: index)
                            dismiss()
                        } label: {
                            HStack(spacing: 24) {
                                ArtworkView(image: entry.track.image).frame(width: 72, height: 72)
                                VStack(alignment: .leading) {
                                    Text(entry.track.title)
                                    Text(entry.track.artistName).font(.caption).opacity(0.75)
                                }
                                Spacer()
                                if isCurrent { Image(systemName: "speaker.wave.2.fill") }
                            }
                        }
                        .jellyRowButton(isActive: isCurrent)
                        .accessibilityIdentifier("tv.queue.\(entry.track.id)")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 32)
            }.navigationTitle(L10n.text("Queue (\(player.queueItems.count))"))
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done")) { dismiss() }.jellySecondaryButton() } }
        }.ephyrioTheme().onExitCommand { dismiss() }
    }
}
