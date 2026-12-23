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
    @State private var showsLyrics = false
    @State private var showsSleepTimer = false
    @FocusState private var focus: Control?
    private enum Control: Hashable { case play, timeline, queue, lyrics, sleepTimer }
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
                                Button(L10n.text("Lyrics"), systemImage: "quote.bubble") { showsLyrics = true }
                                    .jellySecondaryButton()
                                    .focused($focus, equals: .lyrics)
                                    .accessibilityIdentifier("tv.player.lyrics")
                                Button(L10n.text("Sleep timer"), systemImage: context.sleepTimer.isActive ? "moon.zzz.fill" : "moon.zzz") {
                                    showsSleepTimer = true
                                }
                                .buttonStyle(EphyrioFocusButtonStyle(emphasis: .standard, isActive: context.sleepTimer.isActive, activeForeground: Theme.accent))
                                .focused($focus, equals: .sleepTimer)
                                .accessibilityValue(context.sleepTimer.isActive ? L10n.text("On") : L10n.text("Off"))
                                .accessibilityIdentifier("tv.player.sleepTimer")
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
        .sheet(isPresented: $showsLyrics) { TVLyricsView(player: player, lyrics: context.lyrics) }
        .sheet(isPresented: $showsSleepTimer) {
            TVSleepTimerSheet(sleepTimer: context.sleepTimer) { showsSleepTimer = false }
        }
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

private extension SleepTimerPreset {
    @MainActor var displayName: String {
        switch self {
        case .minutes5: L10n.text("5 minutes")
        case .minutes15: L10n.text("15 minutes")
        case .minutes30: L10n.text("30 minutes")
        case .minutes45: L10n.text("45 minutes")
        case .minutes60: L10n.text("1 hour")
        case .endOfTrack: L10n.text("End of track")
        }
    }
}

private struct TVSleepTimerSheet: View {
    let sleepTimer: SleepTimer
    let close: () -> Void
    @FocusState private var focusedPreset: SleepTimerPreset?

    var body: some View {
        VStack(spacing: 28) {
            Text(L10n.text("Sleep timer")).font(.title2.bold())
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(SleepTimerPreset.allCases) { preset in
                        let selected = isSelected(preset)
                        Button {
                            sleepTimer.start(preset)
                            close()
                        } label: {
                            HStack(spacing: 16) {
                                Image(systemName: "moon.zzz")
                                Text(preset.displayName)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark").fontWeight(.bold)
                                }
                            }
                        }
                        .jellyRowButton(isActive: selected)
                        .focused($focusedPreset, equals: preset)
                        .accessibilityIdentifier("tv.sleepTimer.preset.\(preset.rawValue)")
                    }
                    if sleepTimer.isActive {
                        Button(role: .destructive) {
                            sleepTimer.cancel()
                            close()
                        } label: {
                            HStack(spacing: 16) {
                                Image(systemName: "moon.zzz.fill")
                                Text(L10n.text("Turn off timer"))
                                Spacer()
                            }
                        }
                        .jellyRowButton()
                        .accessibilityIdentifier("tv.sleepTimer.turnOff")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 16)
            }
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .onAppear { focusedPreset = .minutes5 }
        .onExitCommand(perform: close)
    }

    private func isSelected(_ preset: SleepTimerPreset) -> Bool {
        if case .endOfTrack = sleepTimer.mode { return preset == .endOfTrack }
        return false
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

private struct TVLyricsView: View {
    let player: PlayerEngine
    let lyrics: LyricsModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedLine: Int?

    var body: some View {
        ZStack {
            if let track = player.currentTrack {
                ArtworkView(image: track.image, cornerRadius: 0)
                    .blur(radius: 75)
                    .opacity(0.20)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
            HStack(alignment: .top, spacing: 64) {
                sidebar
                lyricsContent
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 56)
        }
        .task(id: player.currentTrack?.id) {
            if let id = player.currentTrack?.id {
                lyrics.load(for: id)
            }
        }
        .ephyrioTheme()
        .onExitCommand { dismiss() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let track = player.currentTrack {
                ArtworkView(image: track.image, cornerRadius: 20, pixelWidth: 900)
                    .frame(width: 320, height: 320)
                    .accessibilityHidden(true)
                Text(track.title)
                    .font(.title3.bold())
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Text(track.artistName)
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
                Text(verbatim: "\(clock(player.elapsed)) / \(clock(player.duration))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("tv.lyrics.elapsed")
            }
            Spacer(minLength: 16)
        }
        .frame(width: 380, alignment: .leading)
    }

    @ViewBuilder
    private var lyricsContent: some View {
        switch lyrics.state {
        case .idle, .loading:
            VStack(spacing: 16) {
                ProgressView()
                Text(L10n.text("Loading lyrics…"))
                    .font(.title3)
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("tv.lyrics.loading")

        case .unavailable:
            ContentUnavailableView(
                L10n.text("No lyrics available"),
                systemImage: "quote.bubble",
                description: Text(L10n.text("Lyrics from your Jellyfin server appear here when available."))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("tv.lyrics.unavailable")

        case .failed(_, let message):
            VStack(spacing: 20) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.gold)
                    .accessibilityHidden(true)
                Text(L10n.key(message))
                    .font(.title3)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                Button(L10n.text("Retry")) { lyrics.retry() }
                    .jellySecondaryButton()
                    .accessibilityIdentifier("tv.lyrics.retry")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .loaded(_, let trackLyrics):
            if trackLyrics.isSynced {
                syncedList(trackLyrics)
            } else {
                unsyncedList(trackLyrics)
            }
        }
    }

    private func syncedList(_ trackLyrics: TrackLyrics) -> some View {
        let activeIndex = trackLyrics.activeLineIndex(at: player.elapsed)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(trackLyrics.lines) { line in
                        let isActive = activeIndex == line.id
                        Button {
                            if let start = line.startTime {
                                Task { await player.seek(to: start) }
                            }
                        } label: {
                            Text(line.text)
                                .font(.title2.bold())
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(TVLyricLineButtonStyle(isActive: isActive, reduceMotion: reduceMotion))
                        .id(line.id)
                        .focused($focusedLine, equals: line.id)
                        .accessibilityLabel(line.text)
                        .accessibilityValue(isActive ? L10n.text("Current line") : "")
                        .accessibilityHint(L10n.text("Jump to this line"))
                        .accessibilityIdentifier("tv.lyrics.line.\(line.id)")
                    }
                }
                .padding(.vertical, 32)
                .padding(.horizontal, 12)
            }
            .onAppear {
                if let target = activeIndex {
                    scrollTo(target, proxy: proxy, animated: false)
                }
            }
            .onChange(of: activeIndex) { _, target in
                guard focusedLine == nil, let target else { return }
                scrollTo(target, proxy: proxy, animated: !reduceMotion)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func unsyncedList(_ trackLyrics: TrackLyrics) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                Text(L10n.text("Unsynced lyrics"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("tv.lyrics.unsynced")
                ForEach(trackLyrics.lines) { line in
                    Text(line.text)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.text.opacity(0.92))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 24)
        }
        .focusable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scrollTo(_ lineID: Int, proxy: ScrollViewProxy, animated: Bool) {
        let anchor = UnitPoint(x: 0.5, y: 0.30)
        if animated {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(lineID, anchor: anchor)
            }
        } else {
            proxy.scrollTo(lineID, anchor: anchor)
        }
    }

    private func clock(_ seconds: TimeInterval) -> String {
        let value = seconds.isFinite ? Int(max(seconds, 0)) : 0
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private struct TVLyricLineButtonStyle: ButtonStyle {
    let isActive: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, isActive: isActive, reduceMotion: reduceMotion)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let isActive: Bool
        let reduceMotion: Bool
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .foregroundStyle(isFocused ? Theme.onAccent : (isActive ? Theme.text : Theme.text.opacity(0.45)))
                .background(
                    isFocused ? Theme.accent : (isActive ? Theme.ink3 : Color.clear),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .scaleEffect(isFocused ? 1.02 : 1.0, anchor: .leading)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isFocused)
        }
    }
}
