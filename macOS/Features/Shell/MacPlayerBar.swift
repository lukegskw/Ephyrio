import SwiftUI
import JellyCore

struct MacPlayerBar: View {
    let player: PlayerEngine
    @Binding var showsQueue: Bool
    @Binding var showsLyrics: Bool
    var workspace: MacWorkspace? = nil
    let expand: (() -> Void)?
    @State private var showsEqualizer = false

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
                        HStack(spacing: 6) {
                            Text(player.isBuffering ? L10n.text("Buffering…") : player.isPlaying ? L10n.text("Playing") : L10n.text("Paused"))
                                .font(.caption2).foregroundStyle(Theme.muted).accessibilityIdentifier("mac.player.state")
                            if let info = player.streamInfo {
                                StreamQualityBadge(info: info, compact: true)
                            }
                        }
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
                if let streaming = workspace?.context.streaming {
                    Button { showsEqualizer.toggle() } label: {
                        Image(systemName: "slider.vertical.3")
                            .foregroundStyle(streaming.equalizer.isEnabled ? Theme.accent : Theme.text)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.text("Equalizer"))
                    .accessibilityLabel(L10n.text("Equalizer"))
                    .accessibilityValue(EqualizerCopy.summary(for: streaming.equalizer))
                    .accessibilityIdentifier("mac.player.equalizer")
                    .popover(isPresented: $showsEqualizer) { MacEqualizerView(streaming: streaming) }
                }
                if let sleepTimer = workspace?.context.sleepTimer {
                    MacSleepTimerMenu(sleepTimer: sleepTimer, identifier: "mac.player.sleepTimer")
                }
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
            }.frame(width: 268)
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

extension SleepTimerPreset {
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

struct MacSleepTimerMenu: View {
    let sleepTimer: SleepTimer
    let identifier: String

    var body: some View {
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
                .foregroundStyle(sleepTimer.isActive ? Theme.accent : Theme.text)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L10n.text("Sleep timer"))
        .accessibilityLabel(L10n.text("Sleep timer"))
        .accessibilityValue(sleepTimer.isActive ? L10n.text("On") : L10n.text("Off"))
        .accessibilityIdentifier(identifier)
    }
}

private struct MacScrubber: View {
    let player: PlayerEngine
    @State private var value = 0.0
    @State private var isDragging = false
    @State private var isSeeking = false
    @State private var seekGeneration = 0

    var body: some View {
        let duration = max(player.duration, 0)
        let canSeek = player.currentTrack != nil && duration > 0
        let thumbRadius: CGFloat = isDragging ? 6 : 5
        let trackHeight: CGFloat = isDragging ? 5 : 4

        HStack(spacing: 8) {
            Text(clock(value)).frame(width: 42, alignment: .trailing)
                .accessibilityIdentifier("mac.player.elapsed")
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
                        .fill(Theme.accent)
                        .frame(width: max(thumbX, trackHeight), height: trackHeight)
                        .position(x: max(thumbX, trackHeight) / 2, y: midY)
                    Circle()
                        .fill(Theme.text)
                        .frame(width: thumbRadius * 2, height: thumbRadius * 2)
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
            .frame(height: 20)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.text("Playback position"))
            .accessibilityValue(L10n.text("\(clock(value)) of \(clock(player.duration))"))
            .accessibilityIdentifier("mac.player.position")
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
            .disabled(!canSeek)
            Text(clock(player.duration)).frame(width: 42, alignment: .leading).accessibilityHidden(true)
        }
        .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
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

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds.isFinite ? max(seconds, 0) : 0).formatted(.time(pattern: .minuteSecond))
    }
}
