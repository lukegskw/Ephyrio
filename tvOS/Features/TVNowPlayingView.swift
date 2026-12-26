import SwiftUI
import UIKit
import JellyCore

struct TVNowPlayingView: View {
    let context: TVContext
    @Environment(\.artworkStore) private var store
    @State private var wash: Color?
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
    @State private var showsAmbient = false
    @State private var showsEqualizer: Bool = {
        #if DEBUG
        return StoreCaptureMode.isActive && StoreCaptureMode.scene == "equalizer"
        #else
        return false
        #endif
    }()
    @State private var previewElapsed: TimeInterval? = nil
    @State private var scrubOriginElapsed: TimeInterval? = nil
    @State private var scrubStepSeconds: TimeInterval = 10
    @State private var lastScrubDirection: Int = 0
    @State private var lastScrubTime: Date = .distantPast
    @State private var scrubCommitTask: Task<Void, Never>? = nil
    @State private var shuttleRate: Int = 0
    @State private var shuttleTask: Task<Void, Never>? = nil
    @State private var isHoldingScan = false
    @State private var lastHoldEndedAt: Date = .distantPast
    @FocusState private var focus: Control?
    private enum Control: Hashable { case play, timeline, queue, lyrics, ambient, favorite, sleepTimer, equalizer }
    private var player: PlayerEngine { context.player }

    var body: some View {
        Group {
            if let track = player.currentTrack {
                ZStack {
                    TVLivingRoomBackdrop(image: track.image, wash: wash)
                    HStack(alignment: .top, spacing: 80) {
                        ArtworkView(image: track.image, cornerRadius: 24, pixelWidth: 1200)
                            .frame(width: 480, height: 480)
                        VStack(alignment: .leading, spacing: 24) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(track.title).font(.largeTitle.bold()).lineLimit(2).accessibilityIdentifier("tv.player.title")
                                Text(track.artistName).font(.title2).foregroundStyle(Theme.muted).lineLimit(1)
                                Text(track.album?.name ?? " ").foregroundStyle(Theme.muted).lineLimit(1).opacity(track.album == nil ? 0 : 1).accessibilityHidden(track.album == nil)
                                if let info = player.streamInfo {
                                    StreamQualityBadge(info: info, interactive: false)
                                }
                            }
                            .frame(minHeight: 224, alignment: .topLeading)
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
                            Button {
                                handleTimelineSelect()
                            } label: {
                                VStack(spacing: 14) {
                                    GeometryReader { geo in
                                        let width = geo.size.width
                                        let knobSize: CGFloat = (focus == .timeline || previewElapsed != nil) ? 18 : 10
                                        let usable = max(width - knobSize, 1)
                                        let knobX = knobSize / 2 + CGFloat(displayedProgress) * usable
                                        let trackColor = focus == .timeline ? Theme.onAccent.opacity(0.28) : Theme.line
                                        let fillColor = focus == .timeline ? Theme.onAccent : Theme.accent
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(trackColor)
                                                .frame(width: width, height: 8)
                                                .position(x: width / 2, y: geo.size.height / 2)
                                            Capsule()
                                                .fill(fillColor)
                                                .frame(width: max(knobX, 8), height: 8)
                                                .position(x: max(knobX, 8) / 2, y: geo.size.height / 2)
                                            Circle()
                                                .fill(fillColor)
                                                .frame(width: knobSize, height: knobSize)
                                                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                                                .position(x: knobX, y: geo.size.height / 2)
                                        }
                                    }
                                    .frame(height: 20)
                                    ZStack {
                                        HStack {
                                            Text(clock(displayedElapsed))
                                            Spacer()
                                            Text("−" + clock(max(player.duration - displayedElapsed, 0)))
                                        }
                                        if let badge = statusBadge {
                                            Text(badge)
                                                .font(.caption.weight(.bold).monospacedDigit())
                                                .foregroundStyle(Theme.accent)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 4)
                                                .background(Theme.ink.opacity(0.85), in: Capsule())
                                        } else if focus == .timeline {
                                            Text(L10n.text("Hold ◀/▶ for 2×–4×"))
                                                .font(.caption2)
                                                .opacity(0.75)
                                        }
                                    }
                                    .font(.caption.monospacedDigit())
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
                            .accessibilityLabel(L10n.text("Playback position: \(clock(displayedElapsed))"))
                            .accessibilityHint(L10n.text("Tap left or right to skip 10 seconds, or hold for 2× to 4×"))
                            .accessibilityIdentifier("tv.player.position")
                            .onMoveCommand { direction in
                                handleTimelineMove(direction)
                            }
                            .onPlayPauseCommand {
                                if shuttleRate != 0 {
                                    commitPreviewAndStopShuttle(resumeIfPaused: true)
                                } else if scrubCommitTask != nil {
                                    commitPreviewAndStopShuttle()
                                } else {
                                    player.togglePlayPause()
                                }
                            }
                            .onExitCommand {
                                if shuttleRate != 0 || previewElapsed != nil {
                                    cancelScrubToOrigin()
                                }
                            }
                            VStack(alignment: .leading, spacing: 18) {
                                HStack(spacing: 24) {
                                    Button(L10n.text("Queue (\(player.queueItems.count))"), systemImage: "list.bullet") { showsQueue = true }
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .jellySecondaryButton()
                                        .focused($focus, equals: .queue).accessibilityIdentifier("tv.player.queue")
                                    Button(L10n.text("Lyrics"), systemImage: "quote.bubble") { showsLyrics = true }
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .jellySecondaryButton()
                                        .focused($focus, equals: .lyrics)
                                        .accessibilityIdentifier("tv.player.lyrics")
                                    Button(L10n.text("Ambient"), systemImage: "sparkles.tv") { showsAmbient = true }
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .jellySecondaryButton()
                                        .focused($focus, equals: .ambient)
                                        .accessibilityIdentifier("tv.player.ambient")
                                }
                                HStack(spacing: 24) {
                                    Button(track.isFavorite ? L10n.text("Unfavorite") : L10n.text("Favorite"), systemImage: track.isFavorite ? "heart.fill" : "heart") {
                                        favoritePending = true
                                        Task {
                                            defer { favoritePending = false }
                                            favoriteFailed = !(await context.favorite(track.id, !track.isFavorite))
                                        }
                                    }
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .buttonStyle(EphyrioFocusButtonStyle(emphasis: .standard, isActive: track.isFavorite, activeForeground: Theme.gold))
                                    .disabled(favoritePending)
                                    .focused($focus, equals: .favorite)
                                    Button(L10n.text("Sleep timer"), systemImage: context.sleepTimer.isActive ? "moon.zzz.fill" : "moon.zzz") {
                                        showsSleepTimer = true
                                    }
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .buttonStyle(EphyrioFocusButtonStyle(emphasis: .standard, isActive: context.sleepTimer.isActive, activeForeground: Theme.accent))
                                    .focused($focus, equals: .sleepTimer)
                                    .accessibilityValue(context.sleepTimer.isActive ? L10n.text("On") : L10n.text("Off"))
                                    .accessibilityIdentifier("tv.player.sleepTimer")
                                    Button(L10n.text("Equalizer"), systemImage: "slider.vertical.3") {
                                        showsEqualizer = true
                                    }
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .buttonStyle(EphyrioFocusButtonStyle(emphasis: .standard, isActive: context.streaming.equalizer.isEnabled, activeForeground: Theme.accent))
                                    .focused($focus, equals: .equalizer)
                                    .accessibilityValue(context.streaming.equalizer.isEnabled ? L10n.text("On") : L10n.text("Off"))
                                    .accessibilityIdentifier("tv.player.equalizer")
                                }
                            }
                            ZStack(alignment: .leading) {
                                if let error = player.error {
                                    Text(L10n.key(UserFacingError.message(error)))
                                        .font(.caption)
                                        .foregroundStyle(Theme.gold)
                                        .lineLimit(1)
                                } else if player.isBuffering {
                                    Text(L10n.text("Buffering…"))
                                        .font(.caption)
                                        .foregroundStyle(Theme.muted)
                                        .lineLimit(1)
                                }
                            }
                            .frame(height: 28, alignment: .leading)
                        }.frame(width: 950, alignment: .leading)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center).padding(.horizontal, 90).padding(.vertical, 30)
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
        .sheet(isPresented: $showsEqualizer) {
            TVEqualizerView(streaming: context.streaming) { showsEqualizer = false }
        }
        .fullScreenCover(isPresented: $showsAmbient) {
            TVAmbientView(context: context)
        }
        .task(id: player.currentTrack?.image) {
            wash = nil
            guard let image = player.currentTrack?.image, let store else { return }
            wash = await store.washColor(for: image, width: 600).map(\.color)
        }
        .task(id: player.currentTrack?.id) {
            if let id = player.currentTrack?.id { await context.refreshFavorite(id) }
        }
        .alert(L10n.text("Couldn't update favorite. Check your connection and retry."), isPresented: $favoriteFailed) { Button(L10n.text("OK"), role: .cancel) {} }
        .onChange(of: focus) { _, newFocus in
            if newFocus != .timeline {
                isHoldingScan = false
                commitPendingScrubIfAny()
            }
        }
        .onChange(of: player.playSessionID) { _, _ in resetScrubState() }
        .onDisappear { resetScrubState() }
        .background {
            TVTimelinePressBridge(
                isEnabled: isTimelineScanEligible,
                onHoldBegan: { direction in handleTimelineHoldBegan(direction: direction) },
                onHoldEnded: { direction in handleTimelineHoldEnded(direction: direction) }
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        }
    }

    private var isTimelineScanEligible: Bool {
        focus == .timeline
            && !showsQueue && !showsLyrics && !showsSleepTimer && !showsEqualizer && !showsAmbient
            && player.duration.isFinite && player.duration > 0
    }

    private var displayedElapsed: TimeInterval { previewElapsed ?? player.elapsed }

    private var displayedProgress: Double {
        guard player.duration.isFinite, player.duration > 0 else { return 0 }
        return min(max(displayedElapsed / player.duration, 0), 1)
    }

    private var statusBadge: String? {
        if shuttleRate != 0 {
            return shuttleRate > 0 ? "\(shuttleRate)× »" : "« \(abs(shuttleRate))×"
        }
        if previewElapsed != nil, lastScrubDirection != 0 {
            return lastScrubDirection > 0 ? "+\(Int(scrubStepSeconds))s »" : "« -\(Int(scrubStepSeconds))s"
        }
        return nil
    }

    private func cancelScrubToOrigin() {
        resetScrubState()
    }

    private func handleTimelineSelect() {
        if shuttleRate != 0 {
            commitPreviewAndStopShuttle(resumeIfPaused: true)
        } else if previewElapsed != nil {
            commitPreviewAndStopShuttle()
        } else {
            player.togglePlayPause()
        }
    }

    private func handleTimelineHoldBegan(direction: Int) {
        guard isTimelineScanEligible else { return }
        isHoldingScan = true
        scrubCommitTask?.cancel()
        scrubCommitTask = nil
        if shuttleRate == 0 {
            startShuttle(rate: direction > 0 ? 2 : -2)
        }
    }

    private func handleTimelineHoldEnded(direction: Int) {
        isHoldingScan = false
        lastHoldEndedAt = Date()
    }

    private func handleTimelineMove(_ direction: MoveCommandDirection) {
        switch direction {
        case .up:
            isHoldingScan = false
            commitPendingScrubIfAny()
            focus = .play
        case .down:
            isHoldingScan = false
            commitPendingScrubIfAny()
            focus = .queue
        case .left, .right:
            // Suppress OS key-repeat events while holding an arrow to scan (and brief trailing repeats on key-up).
            guard !isHoldingScan, Date().timeIntervalSince(lastHoldEndedAt) > 0.12 else { return }
            if shuttleRate != 0 {
                stepShuttle(forward: direction == .right)
            } else {
                stepScrub(direction: direction == .right ? 1 : -1)
            }
        default:
            break
        }
    }

    private func stepScrub(direction: Int) {
        let now = Date()
        if direction == lastScrubDirection && now.timeIntervalSince(lastScrubTime) < 0.65 {
            switch scrubStepSeconds {
            case ..<20: scrubStepSeconds = 20
            case ..<30: scrubStepSeconds = 30
            default: scrubStepSeconds = 60
            }
        } else {
            scrubStepSeconds = 10
            lastScrubDirection = direction
        }
        lastScrubTime = now
        if scrubOriginElapsed == nil { scrubOriginElapsed = player.elapsed }
        let base = previewElapsed ?? player.elapsed
        let duration = max(player.duration, 0)
        previewElapsed = min(max(base + Double(direction) * scrubStepSeconds, 0), duration)
        scrubCommitTask?.cancel()
        // Slightly longer than the 350 ms press-and-hold threshold so holding an arrow smoothly promotes into 2× scan.
        scrubCommitTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            commitPreviewAndStopShuttle()
        }
    }

    private func stepShuttle(forward: Bool) {
        let rates = [-4, -3, -2, 2, 3, 4]
        guard let index = rates.firstIndex(of: shuttleRate) else {
            startShuttle(rate: forward ? 2 : -2)
            return
        }
        let next = forward ? min(index + 1, rates.count - 1) : max(index - 1, 0)
        guard rates[next] != shuttleRate else { return }
        startShuttle(rate: rates[next])
    }

    /// Timeline seconds per real second for each Apple TV scan speed (`2×`, `3×`, `4×`).
    private static func scanSecondsPerSecond(for rate: Int) -> TimeInterval {
        switch abs(rate) {
        case 2: return 4
        case 3: return 10
        case 4: return 24
        default: return 0
        }
    }

    private func startShuttle(rate: Int) {
        guard player.duration.isFinite, player.duration > 0 else { return }
        scrubCommitTask?.cancel()
        scrubCommitTask = nil
        shuttleTask?.cancel()
        shuttleRate = rate
        if scrubOriginElapsed == nil { scrubOriginElapsed = player.elapsed }
        if previewElapsed == nil { previewElapsed = player.elapsed }
        shuttleTask = Task { @MainActor in
            while !Task.isCancelled && shuttleRate != 0 {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { break }
                let duration = max(player.duration, 0)
                let sign: Double = shuttleRate >= 0 ? 1 : -1
                let delta = sign * Self.scanSecondsPerSecond(for: shuttleRate) * 0.05
                let next = (previewElapsed ?? player.elapsed) + delta
                if next <= 0 || (duration > 0 && next >= duration) {
                    previewElapsed = min(max(next, 0), duration)
                    commitPreviewAndStopShuttle()
                    break
                }
                previewElapsed = next
            }
        }
    }

    private func commitPendingScrubIfAny() {
        guard shuttleRate != 0 || scrubCommitTask != nil else { return }
        commitPreviewAndStopShuttle()
    }

    private func commitPreviewAndStopShuttle(resumeIfPaused: Bool = false) {
        let wasActive = shuttleRate != 0 || scrubCommitTask != nil || previewElapsed != nil
        scrubCommitTask?.cancel()
        scrubCommitTask = nil
        shuttleTask?.cancel()
        shuttleTask = nil
        shuttleRate = 0
        isHoldingScan = false
        scrubOriginElapsed = nil
        lastScrubDirection = 0
        scrubStepSeconds = 10
        guard wasActive, let target = previewElapsed else { return }
        let session = player.playSessionID
        Task { @MainActor in
            await player.seek(to: target)
            if resumeIfPaused && !player.isPlaying {
                player.play()
            }
            if player.playSessionID == session, previewElapsed == target {
                previewElapsed = nil
            }
        }
    }

    private func resetScrubState() {
        scrubCommitTask?.cancel()
        scrubCommitTask = nil
        shuttleTask?.cancel()
        shuttleTask = nil
        previewElapsed = nil
        scrubOriginElapsed = nil
        shuttleRate = 0
        isHoldingScan = false
        lastScrubDirection = 0
        scrubStepSeconds = 10
    }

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
    @Environment(\.artworkStore) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedLine: Int?
    @State private var wash: Color?
    @State private var userBrowsingUntil: Date = .distantPast
    @State private var lastAutoScrolledID: Int?

    var body: some View {
        ZStack {
            TVLivingRoomBackdrop(image: player.currentTrack?.image, wash: wash)
            HStack(alignment: .top, spacing: 64) {
                sidebar
                lyricsContent
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 56)
        }
        .task(id: player.currentTrack?.image) {
            wash = nil
            guard let image = player.currentTrack?.image, let store else { return }
            wash = await store.washColor(for: image, width: 600).map(\.color)
        }
        .task(id: player.currentTrack?.id) {
            if let id = player.currentTrack?.id {
                lyrics.load(for: id)
            }
        }
        .onChange(of: focusedLine) { _, line in
            guard let line, line != lastAutoScrolledID else { return }
            userBrowsingUntil = Date().addingTimeInterval(4)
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
                    lastAutoScrolledID = target
                }
            }
            .onChange(of: activeIndex) { _, target in
                guard let target, Date() >= userBrowsingUntil else { return }
                lastAutoScrolledID = target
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

private struct TVLivingRoomBackdrop: View {
    let image: ImageRef?
    let wash: Color?

    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: (wash ?? Theme.brandTint).opacity(0.74), location: 0.0),
                    .init(color: (wash ?? Theme.brandTint).opacity(0.38), location: 0.42),
                    .init(color: Theme.ink, location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let image {
                ArtworkView(image: image, cornerRadius: 0)
                    .blur(radius: 78)
                    .opacity(0.22)
                    .scaleEffect(1.08)
            }
            RadialGradient(
                colors: [(wash ?? Theme.accent).opacity(0.30), .clear],
                center: .topTrailing,
                startRadius: 24,
                endRadius: 920
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct TVAmbientView: View {
    let context: TVContext

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.artworkStore) private var store
    @State private var wash: Color?
    @State private var breathes = false
    @FocusState private var isFocused: Bool

    private var player: PlayerEngine { context.player }

    var body: some View {
        Group {
            if let track = player.currentTrack {
                ZStack {
                    ambientBackground(track: track)
                    VStack(spacing: 18) {
                        ArtworkView(image: track.image, cornerRadius: 28, pixelWidth: 1200)
                            .frame(width: 520, height: 520)
                            .shadow(color: .black.opacity(0.55), radius: 42, y: 22)
                        VStack(spacing: 4) {
                            Text(track.title)
                                .font(.title.bold())
                                .lineLimit(1)
                                .accessibilityIdentifier("tv.ambient.title")
                            Text(track.artistName)
                                .font(.title3)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                            if let album = track.album {
                                Text(album.name)
                                    .font(.body)
                                    .foregroundStyle(Theme.muted)
                                    .lineLimit(1)
                            }
                        }
                        VStack(spacing: 8) {
                            ProgressView(value: progress)
                                .progressViewStyle(.linear)
                                .tint(Theme.accent)
                                .frame(maxWidth: 700)
                            HStack {
                                Text(clock(player.elapsed))
                                Spacer()
                                Text("−" + clock(max(player.duration - player.elapsed, 0)))
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: 700)
                        }
                        ZStack {
                            if let line = activeLyricLine {
                                Text(line)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(Theme.text)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .contentTransition(.opacity)
                                    .transition(.opacity)
                                    .accessibilityIdentifier("tv.ambient.lyric")
                            }
                        }
                        .frame(maxWidth: 920, minHeight: 68)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: activeLyricLine)
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 36)
                }
            } else {
                ContentUnavailableView(
                    L10n.text("Nothing playing"),
                    systemImage: "music.note",
                    description: Text(L10n.text("Choose music from Home, Library or Search."))
                )
            }
        }
        .task(id: player.currentTrack?.image) {
            wash = nil
            guard let image = player.currentTrack?.image, let store else { return }
            wash = await store.washColor(for: image, width: 600).map(\.color)
        }
        .task(id: player.currentTrack?.id) {
            if let id = player.currentTrack?.id {
                context.lyrics.load(for: id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onPlayPauseCommand { player.togglePlayPause() }
        .onMoveCommand { direction in
            switch direction {
            case .left:
                player.previous()
            case .right:
                player.next()
            default:
                break
            }
        }
        .onExitCommand { dismiss() }
        .ephyrioTheme()
    }

    @ViewBuilder
    private func ambientBackground(track: Track) -> some View {
        ZStack {
            TVLivingRoomBackdrop(image: track.image, wash: wash)
            Circle()
                .fill((wash ?? Theme.accent).opacity(0.24))
                .frame(width: 980, height: 980)
                .blur(radius: 140)
                .scaleEffect(reduceMotion ? 1 : (breathes ? 1.12 : 0.92))
                .offset(x: 280, y: -180)
                .animation(reduceMotion ? nil : .easeInOut(duration: 6).repeatForever(autoreverses: true), value: breathes)
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            breathes = true
        }
        .onChange(of: reduceMotion) { _, reduced in
            breathes = !reduced
        }
    }

    private var progress: Double {
        guard player.duration.isFinite, player.duration > 0 else { return 0 }
        return min(max(player.elapsed / player.duration, 0), 1)
    }

    private var activeLyricLine: String? {
        guard let lyrics = context.lyrics.state.lyrics, lyrics.isSynced,
              let index = lyrics.activeLineIndex(at: player.elapsed),
              lyrics.lines.indices.contains(index) else { return nil }
        return lyrics.lines[index].text
    }

    private func clock(_ seconds: TimeInterval) -> String {
        let value = seconds.isFinite ? Int(max(seconds, 0)) : 0
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

/// Detects press-and-hold on Left/Right arrow buttons (Siri Remote clickpad, IR remote, or Simulator arrow keys)
/// while the timeline control is focused, without adding any focusable or hit-testable view above the SwiftUI Button.
private struct TVTimelinePressBridge: UIViewRepresentable {
    var isEnabled: Bool
    var onHoldBegan: (Int) -> Void
    var onHoldEnded: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onHoldBegan: onHoldBegan, onHoldEnded: onHoldEnded)
    }

    func makeUIView(context: Context) -> PressBridgeView {
        let view = PressBridgeView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        context.coordinator.setEnabled(isEnabled)
        return view
    }

    func updateUIView(_ uiView: PressBridgeView, context: Context) {
        context.coordinator.onHoldBegan = onHoldBegan
        context.coordinator.onHoldEnded = onHoldEnded
        context.coordinator.attach(to: uiView.window)
        context.coordinator.setEnabled(isEnabled)
    }

    static func dismantleUIView(_ uiView: PressBridgeView, coordinator: Coordinator) {
        uiView.onWindowChange = nil
        coordinator.detach()
    }

    final class PressBridgeView: UIView {
        var onWindowChange: ((UIWindow?) -> Void)?

        override var canBecomeFocused: Bool { false }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil {
                onWindowChange?(nil)
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?(window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onHoldBegan: (Int) -> Void
        var onHoldEnded: (Int) -> Void

        private weak var attachedWindow: UIWindow?
        private var leftRecognizer: UILongPressGestureRecognizer?
        private var rightRecognizer: UILongPressGestureRecognizer?
        private var activeHoldDirection: Int = 0
        private var enabled = false

        init(onHoldBegan: @escaping (Int) -> Void, onHoldEnded: @escaping (Int) -> Void) {
            self.onHoldBegan = onHoldBegan
            self.onHoldEnded = onHoldEnded
            super.init()
        }

        func attach(to window: UIWindow?) {
            guard attachedWindow !== window else { return }
            detach()
            guard let window else { return }

            let left = makeRecognizer(pressType: .leftArrow, action: #selector(handleLeft(_:)))
            let right = makeRecognizer(pressType: .rightArrow, action: #selector(handleRight(_:)))
            window.addGestureRecognizer(left)
            window.addGestureRecognizer(right)
            attachedWindow = window
            leftRecognizer = left
            rightRecognizer = right
            applyEnabledState()
        }

        func detach() {
            if activeHoldDirection != 0 {
                let direction = activeHoldDirection
                activeHoldDirection = 0
                onHoldEnded(direction)
            }
            if let window = attachedWindow {
                if let left = leftRecognizer { window.removeGestureRecognizer(left) }
                if let right = rightRecognizer { window.removeGestureRecognizer(right) }
            }
            attachedWindow = nil
            leftRecognizer = nil
            rightRecognizer = nil
        }

        func setEnabled(_ newValue: Bool) {
            guard enabled != newValue else { return }
            enabled = newValue
            if !newValue, activeHoldDirection != 0 {
                let direction = activeHoldDirection
                activeHoldDirection = 0
                onHoldEnded(direction)
            }
            applyEnabledState()
        }

        private func applyEnabledState() {
            leftRecognizer?.isEnabled = enabled
            rightRecognizer?.isEnabled = enabled
        }

        private func makeRecognizer(pressType: UIPress.PressType, action: Selector) -> UILongPressGestureRecognizer {
            let recognizer = UILongPressGestureRecognizer(target: self, action: action)
            recognizer.allowedPressTypes = [NSNumber(value: pressType.rawValue)]
            recognizer.allowedTouchTypes = []
            recognizer.minimumPressDuration = 0.35
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }

        @objc private func handleLeft(_ recognizer: UILongPressGestureRecognizer) {
            handle(recognizer, direction: -1)
        }

        @objc private func handleRight(_ recognizer: UILongPressGestureRecognizer) {
            handle(recognizer, direction: 1)
        }

        private func handle(_ recognizer: UILongPressGestureRecognizer, direction: Int) {
            switch recognizer.state {
            case .began:
                activeHoldDirection = direction
                onHoldBegan(direction)
            case .ended, .cancelled, .failed:
                if activeHoldDirection == direction {
                    activeHoldDirection = 0
                    onHoldEnded(direction)
                }
            default:
                break
            }
        }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
