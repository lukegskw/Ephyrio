import SwiftUI
import JellyCore

/// The full-screen player: artwork over a faint wash of its colour, scrubber, transport, shuffle/repeat, favorite,
/// unified Devices picker (Chromecast and AirPlay) and the queue (drag to reorder, swipe to remove, tap to jump). Everything goes through the shared engine.
struct NowPlayingView: View {
    let player: PlayerEngine
    let sleepTimer: SleepTimer
    let lyrics: LyricsModel
    let chromecast: ChromecastService
    var isOnline: Bool = true
    var remoteSessions: RemoteSessionController? = nil
    var streaming: StreamingSettingsModel? = nil
    let close: () -> Void

    private enum Panel: Equatable { case artwork, queue, lyrics }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.itemActions) private var actions

    @Environment(\.artworkStore) private var store
    @State private var wash: Color?
    @State private var showsDevices = false
    @State private var showsEqualizer: Bool = {
        #if DEBUG
        return StoreCaptureMode.isActive && StoreCaptureMode.scene == "equalizer"
        #else
        return false
        #endif
    }()
    @State private var panel: Panel = {
        #if DEBUG
        if StoreCaptureMode.isActive {
            if StoreCaptureMode.scene == "queue" { return .queue }
            if StoreCaptureMode.scene == "lyrics" { return .lyrics }
        }
        #endif
        return .artwork
    }()

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if sleepTimer.isActive {
                SleepTimerStatusPill(sleepTimer: sleepTimer)
                    .padding(.top, 4)
            }
            if let device = chromecast.connectedDevice {
                Button { showsDevices = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tv.and.mediabox")
                        Text(L10n.text("Casting to \(device.name)"))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.ink2, in: Capsule())
                }
                .padding(.top, 4)
                .accessibilityIdentifier("nowPlaying.castBanner")
            }
            switch panel {
            case .queue:
                QueueList(player: player)
            case .lyrics:
                compactTrackHeader
                LyricsPanelView(player: player, lyrics: lyrics)
            case .artwork:
                if dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact {
                    ScrollView { artworkAndTitle }.accessibilityIdentifier("nowPlaying.scroll")
                } else {
                    artworkAndTitle
                }
                Spacer(minLength: 8)
            }
            ScrubBar(player: player).padding(.horizontal, 28)
            transport.padding(.top, 8)
            bottomBar.padding(.horizontal, 36).padding(.vertical, 14)
        }
        .foregroundStyle(Theme.text)
        .background {
            LinearGradient(colors: [wash.map { $0.opacity(0.55) } ?? Theme.brandTint, Theme.ink, Theme.ink],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .task(id: player.currentTrack?.image) {
            wash = nil
            guard let image = player.currentTrack?.image, let store else { return }
            wash = await store.washColor(for: image, width: 600).map(\.color)
        }
        .task(id: lyricsLoadKey) {
            if let id = lyricsLoadKey { lyrics.load(for: id) }
        }
        .onChange(of: player.currentTrack == nil) { _, empty in if empty { close() } }
        .sheet(isPresented: $showsDevices) {
            DevicesSheetView(chromecast: chromecast, player: player, isOnline: isOnline, remoteSessions: remoteSessions) { showsDevices = false }
                .environment(\.dynamicTypeSize, dynamicTypeSize)
        }
        .sheet(isPresented: $showsEqualizer) {
            if let streaming {
                EqualizerSheetView(streaming: streaming) { showsEqualizer = false }
                    .ephyrioTheme()
            }
        }
        // No identifier on this container: it would replace the identifiers of everything inside it.
    }

    private var lyricsLoadKey: String? {
        panel == .lyrics ? player.currentTrack?.id : nil
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel(L10n.text("Close"))
            .accessibilityIdentifier("nowPlaying.close")
            Spacer()
            Text(topBarTitle)
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let track = player.currentTrack {
                Menu { TrackMenuItems(track: track) } label: {
                    Image(systemName: "ellipsis").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.text("More"))
                .accessibilityIdentifier("nowPlaying.more")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, verticalSizeClass == .compact ? 10 : 20)
    }

    @ViewBuilder
    private var compactTrackHeader: some View {
        if let track = player.currentTrack {
            HStack(spacing: 12) {
                ArtworkView(image: track.image, cornerRadius: 8, pixelWidth: 160)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.subheadline.bold()).lineLimit(1)
                        .accessibilityIdentifier("nowPlaying.title")
                    Text(track.artistName).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                        .accessibilityIdentifier("nowPlaying.artist")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { actions.setFavorite(track.id, !track.isFavorite) } label: {
                    Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                        .font(.title3)
                        .foregroundStyle(track.isFavorite ? Theme.gold : Theme.text)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(track.isFavorite ? L10n.text("Remove from favorites") : L10n.text("Add to favorites"))
                .accessibilityIdentifier("nowPlaying.favorite")
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder
    private var artworkAndTitle: some View {
        if let track = player.currentTrack {
            VStack(spacing: 22) {
                ArtworkView(image: track.image, cornerRadius: 18, pixelWidth: 900)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxHeight: dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact ? 160 : 360)
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                    .padding(.horizontal, 36)
                    .padding(.top, 12)
                    .accessibilityHidden(true)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title).font(.title3.bold()).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                            .accessibilityIdentifier("nowPlaying.title")
                        Text(track.artistName).font(.body).foregroundStyle(Theme.muted).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            .accessibilityIdentifier("nowPlaying.artist")
                        if let info = player.streamInfo {
                            StreamQualityBadge(info: info)
                                .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { actions.setFavorite(track.id, !track.isFavorite) } label: {
                        Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                            .font(.title2)
                            .foregroundStyle(track.isFavorite ? Theme.gold : Theme.text)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(track.isFavorite ? L10n.text("Remove from favorites") : L10n.text("Add to favorites"))
                    .accessibilityIdentifier("nowPlaying.favorite")
                }
                .padding(.horizontal, 28)
            }
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            control("shuffle", label: L10n.text("Shuffle"), value: player.isShuffled ? L10n.text("On") : L10n.text("Off"), id: "nowPlaying.shuffle",
                    tint: player.isShuffled ? Theme.accent : Theme.text) { player.setShuffle(!player.isShuffled) }
            control("backward.fill", label: L10n.text("Previous track"), id: "nowPlaying.previous", size: 30) { player.previous() }
            Button { player.togglePlayPause() } label: {
                Group {
                    if player.isBuffering && player.isPlaying { ProgressView().controlSize(.large).tint(Theme.ink) }
                    else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 30)) }
                }
                .foregroundStyle(Theme.ink)
                .frame(width: 68, height: 68)
                .background(Theme.text, in: Circle())
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel(player.isPlaying ? L10n.text("Pause") : L10n.text("Play"))
            .accessibilityIdentifier("nowPlaying.playPause")
            control("forward.fill", label: L10n.text("Next track"), id: "nowPlaying.next", size: 30,
                    disabled: player.queueState.indexAfterCurrent(automatic: false) == nil) { player.next() }
            control(player.repeatMode == .one ? "repeat.1" : "repeat", label: L10n.text("Repeat"), value: repeatValue, id: "nowPlaying.repeat",
                    tint: player.repeatMode == .off ? Theme.text : Theme.accent) { player.setRepeat(player.repeatMode.cycled) }
        }
        .padding(.horizontal, 16)
    }

    private var bottomBar: some View {
        HStack {
            Button { panel = panel == .lyrics ? .artwork : .lyrics } label: {
                Image(systemName: panel == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.title3)
                    .foregroundStyle(panel == .lyrics ? Theme.accent : Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("Lyrics"))
            .accessibilityValue(panel == .lyrics ? L10n.text("Shown") : L10n.text("Hidden"))
            .accessibilityIdentifier("nowPlaying.lyrics")
            Spacer()
            Button { showsDevices = true } label: {
                Image(systemName: chromecast.isConnected ? "tv.and.mediabox" : "hifispeaker.2")
                    .font(.title3)
                    .foregroundStyle(chromecast.isConnected ? Theme.accent : Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("Devices"))
            .accessibilityValue(chromecast.connectedDevice?.name ?? L10n.text("This device"))
            .accessibilityIdentifier("nowPlaying.devices")
            if let streaming {
                Spacer()
                Button { showsEqualizer = true } label: {
                    Image(systemName: "slider.vertical.3")
                        .font(.title3)
                        .foregroundStyle(streaming.equalizer.isEnabled ? Theme.accent : Theme.text)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.text("Equalizer"))
                .accessibilityValue(EqualizerCopy.summary(for: streaming.equalizer))
                .accessibilityIdentifier("nowPlaying.equalizer")
            }
            Spacer()
            Menu {
                ForEach(SleepTimerPreset.allCases) { preset in
                    Button(preset.displayName) { sleepTimer.start(preset) }
                }
                if sleepTimer.isActive {
                    Divider()
                    Button(L10n.text("Turn off timer"), role: .destructive) { sleepTimer.cancel() }
                }
            } label: {
                Image(systemName: sleepTimer.isActive ? "moon.zzz.fill" : "moon.zzz")
                    .font(.title3)
                    .foregroundStyle(sleepTimer.isActive ? Theme.accent : Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("Sleep timer"))
            .accessibilityValue(sleepTimer.isActive ? L10n.text("On") : L10n.text("Off"))
            .accessibilityIdentifier("nowPlaying.sleepTimer")
            Spacer()
            Button { panel = panel == .queue ? .artwork : .queue } label: {
                Image(systemName: "list.bullet").font(.title3)
                    .foregroundStyle(panel == .queue ? Theme.accent : Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.text("Queue"))
            .accessibilityValue(panel == .queue ? L10n.text("Shown") : L10n.text("Hidden"))
            .accessibilityIdentifier("nowPlaying.queue")
        }
    }

    private var topBarTitle: String {
        switch panel {
        case .artwork: L10n.text("Now Playing")
        case .queue: L10n.text("Queue")
        case .lyrics: L10n.text("Lyrics")
        }
    }

    private func control(_ symbol: String, label: String, value: String = "", id: String, size: CGFloat = 22, tint: Color = Theme.text,
                         disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(Rectangle())
        }
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityIdentifier(id)
    }

    private var repeatValue: String {
        switch player.repeatMode { case .off: L10n.text("Off"); case .all: L10n.text("All"); case .one: L10n.text("One") }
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

private struct SleepTimerStatusPill: View {
    let sleepTimer: SleepTimer

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = statusText(at: context.date)
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz.fill")
                Text(status).monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.ink2, in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.line, lineWidth: 1) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.text("Sleep timer"))
            .accessibilityValue(status)
            .accessibilityIdentifier("nowPlaying.sleepTimerStatus")
        }
    }

    private func statusText(at date: Date) -> String {
        if let remaining = sleepTimer.remainingSeconds(at: date) {
            return Duration.seconds(max(remaining, 0)).formatted(.time(pattern: .minuteSecond))
        }
        return L10n.text("End of track")
    }
}

// MARK: Scrubber

/// The playback position: a 1:1 finger-tracked scrubber (the engine is asked once, when the finger lifts), with elapsed and remaining time.
private struct ScrubBar: View {
    let player: PlayerEngine
    @State private var value: Double = 0
    @State private var isDragging = false
    @State private var isSeeking = false
    @State private var seekGeneration = 0

    var body: some View {
        let duration = max(player.duration, 0)
        let canSeek = player.currentTrack != nil && duration > 0
        let thumbRadius: CGFloat = isDragging ? 9 : 7
        let trackHeight: CGFloat = isDragging ? 6 : 4

        VStack(spacing: 2) {
            GeometryReader { geo in
                let width = geo.size.width
                let usableWidth = max(width - thumbRadius * 2, 1)
                let fraction = duration > 0 ? min(max(value / duration, 0), 1) : 0
                let thumbX = thumbRadius + CGFloat(fraction) * usableWidth
                let midY = geo.size.height / 2
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.line)
                        .frame(width: width, height: trackHeight)
                        .position(x: width / 2, y: midY)
                    Capsule()
                        .fill(Theme.text)
                        .frame(width: max(thumbX, trackHeight), height: trackHeight)
                        .position(x: max(thumbX, trackHeight) / 2, y: midY)
                    Circle()
                        .fill(Theme.text)
                        .frame(width: thumbRadius * 2, height: thumbRadius * 2)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .position(x: thumbX, y: midY)
                }
                .frame(width: width, height: geo.size.height)
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.12), value: isDragging)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { gesture in
                            isDragging = true
                            let rawFraction = (gesture.location.x - thumbRadius) / usableWidth
                            let clamped = min(max(Double(rawFraction), 0), 1)
                            value = clamped * duration
                        }
                        .onEnded { gesture in
                            let rawFraction = (gesture.location.x - thumbRadius) / usableWidth
                            let clamped = min(max(Double(rawFraction), 0), 1)
                            let target = clamped * duration
                            value = target
                            isDragging = false
                            commitSeek(to: target)
                        },
                    including: canSeek ? .all : .none
                )
            }
            .frame(height: 36)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.text("Position"))
            .accessibilityValue(L10n.text("\(clock(value)) of \(clock(player.duration))"))
            .accessibilityIdentifier("nowPlaying.scrubber")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    let target = min(value + 10, duration)
                    value = target
                    commitSeek(to: target)
                case .decrement:
                    let target = max(value - 10, 0)
                    value = target
                    commitSeek(to: target)
                @unknown default:
                    break
                }
            }
            HStack {
                Text(clock(value)).accessibilityIdentifier("nowPlaying.elapsed")
                Spacer()
                Text("-" + clock(max(player.duration - value, 0))).accessibilityIdentifier("nowPlaying.remaining")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.muted)
            .accessibilityHidden(true)
        }
        .onAppear { value = player.elapsed }
        .onChange(of: player.elapsed) { _, now in
            if !isDragging && !isSeeking { value = now }
        }
        .onChange(of: player.playSessionID) { _, _ in
            isDragging = false
            isSeeking = false
            value = player.elapsed
        }
    }

    private func commitSeek(to target: Double) {
        seekGeneration &+= 1
        let gen = seekGeneration
        let session = player.playSessionID
        isSeeking = true
        Task {
            await player.seek(to: target)
            if seekGeneration == gen {
                isSeeking = false
                if player.playSessionID == session { value = player.elapsed }
            }
        }
    }

    private func clock(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.isFinite ? max(seconds, 0) : 0).formatted(.time(pattern: .minuteSecond))
    }
}

// MARK: Queue

/// The queue as the engine has it: the playing entry is marked, a tap jumps to an entry, the handle on the right
/// reorders and a swipe (or the minus button) removes.
private struct QueueList: View {
    let player: PlayerEngine
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let items = player.queueItems
        List {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let row = Button { player.jump(to: index) } label: {
                    TrackRow(track: item.track, isCurrent: index == player.currentIndex, isPlaying: player.isPlaying)
                }
                .accessibilityLabel(L10n.text("\(item.track.title) by \(item.track.artistName)"))
                .accessibilityValue(index == player.currentIndex ? (player.isPlaying ? L10n.text("Playing") : L10n.text("Paused")) : "")
                .accessibilityIdentifier("nowPlaying.queue.row.\(index)")
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(Theme.line)
                if voiceOver {
                    row.accessibilityActions {
                        Button(L10n.text("Remove from queue")) { player.removeFromQueue(at: index) }
                        if index > 0 { Button(L10n.text("Move up")) { player.moveInQueue(from: index, to: index - 1) } }
                        if index + 1 < items.count { Button(L10n.text("Move down")) { player.moveInQueue(from: index, to: index + 1) } }
                    }
                } else {
                    row
                }
            }
            .onMove { player.moveInQueue(fromOffsets: $0, toOffset: $1) }
            .onDelete { offsets in for index in offsets.sorted(by: >) { player.removeFromQueue(at: index) } }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
        .accessibilityIdentifier("nowPlaying.queueList")
    }
}
