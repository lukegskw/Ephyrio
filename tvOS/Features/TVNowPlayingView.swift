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
                            HStack(spacing: 26) {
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
                                        .tint(Theme.accent).frame(height: 8)
                                    HStack {
                                        Text(clock(player.elapsed))
                                        Spacer()
                                        Text("−" + clock(max(player.duration - player.elapsed, 0)))
                                    }.font(.caption.monospacedDigit())
                                }
                                .foregroundStyle(focus == .timeline ? Theme.ink : Theme.text)
                                .padding(24).frame(minHeight: 112)
                                .background(focus == .timeline ? Theme.text : Theme.ink3,
                                            in: RoundedRectangle(cornerRadius: 20))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20)
                                        .strokeBorder(focus == .timeline ? Theme.text : Theme.line, lineWidth: 2)
                                }
                            }
                            // tvOS's default capsule button clips a multi-line timeline label.
                            .buttonStyle(.plain)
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
                                    .focused($focus, equals: .queue).accessibilityIdentifier("tv.player.queue")
                                Button(track.isFavorite ? L10n.text("Unfavorite") : L10n.text("Favorite"), systemImage: track.isFavorite ? "heart.fill" : "heart") {
                                    favoritePending = true
                                    Task {
                                        defer { favoritePending = false }
                                        favoriteFailed = !(await context.favorite(track.id, !track.isFavorite))
                                    }
                                }.disabled(favoritePending).tint(track.isFavorite ? Theme.gold : Theme.text)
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
        Button(action: action) { Image(systemName: symbol).font(.title2).padding(14) }
            .tint(active ? Theme.accent : Theme.text)
            .accessibilityLabel(title)
            .accessibilityValue(active ? L10n.text("On") : L10n.text("Off"))
    }
}

private struct TVQueueView: View {
    let player: PlayerEngine
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(player.queueItems) { entry in
                    Button {
                        guard let index = player.queueItems.firstIndex(where: { $0.id == entry.id }) else { return }
                        player.jump(to: index)
                        dismiss()
                    } label: {
                        HStack(spacing: 24) {
                            ArtworkView(image: entry.track.image).frame(width: 72, height: 72)
                            VStack(alignment: .leading) {
                                Text(entry.track.title)
                                Text(entry.track.artistName).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let index = player.currentIndex, player.queueItems.indices.contains(index),
                               player.queueItems[index].id == entry.id { Image(systemName: "speaker.wave.2.fill") }
                        }
                    }.accessibilityIdentifier("tv.queue.\(entry.track.id)")
                }
            }.navigationTitle(L10n.text("Queue (\(player.queueItems.count))"))
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done")) { dismiss() } } }
        }.onExitCommand { dismiss() }
    }
}
