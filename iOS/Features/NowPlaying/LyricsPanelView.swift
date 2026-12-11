import SwiftUI
import JellyCore

/// Apple Music-style lyrics surface for iOS Now Playing: large synced lines with smooth auto-scroll,
/// manual scroll takeover with timed resume, tap-to-seek, and plain-text fallback for unsynced lyrics.
struct LyricsPanelView: View {
    let player: PlayerEngine
    let lyrics: LyricsModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var syncedFontSize: CGFloat = 26

    @State private var isUserScrolling = false
    @State private var resumeScrollTask: Task<Void, Never>?

    var body: some View {
        Group {
            switch lyrics.state {
            case .idle, .loading:
                VStack(spacing: 12) {
                    ProgressView().tint(Theme.text)
                    Text(L10n.text("Loading lyrics…"))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("nowPlaying.lyrics.loading")

            case .unavailable:
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.muted)
                        .accessibilityHidden(true)
                    Text(L10n.text("No lyrics available"))
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                    Text(L10n.text("Lyrics from your Jellyfin server appear here when available."))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("nowPlaying.lyrics.unavailable")

            case .failed(_, let message):
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title)
                        .foregroundStyle(Theme.gold)
                        .accessibilityHidden(true)
                    Text(L10n.key(message))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                    Button(L10n.text("Retry")) {
                        lyrics.retry()
                    }
                    .jellySecondaryButton()
                    .accessibilityIdentifier("nowPlaying.lyrics.retry")
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .loaded(_, let trackLyrics):
                if trackLyrics.isSynced {
                    syncedLyricsView(trackLyrics)
                } else {
                    unsyncedLyricsView(trackLyrics)
                }
            }
        }
        .onDisappear {
            resumeScrollTask?.cancel()
            resumeScrollTask = nil
        }
    }

    @ViewBuilder
    private func syncedLyricsView(_ trackLyrics: TrackLyrics) -> some View {
        let activeIndex = trackLyrics.activeLineIndex(at: player.elapsed)
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(trackLyrics.lines) { line in
                            syncedLineButton(line, isActive: activeIndex == line.id, proxy: proxy)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 140)
                }
                .onScrollPhaseChange { _, newPhase in
                    if newPhase == .interacting || newPhase == .decelerating {
                        pauseAutoFollow()
                    }
                }
                .onAppear {
                    if let target = activeIndex {
                        scrollToLine(target, proxy: proxy, animated: false)
                    }
                }
                .onChange(of: activeIndex) { _, target in
                    guard !isUserScrolling, let target else { return }
                    scrollToLine(target, proxy: proxy, animated: !reduceMotion)
                }
                .onChange(of: trackLyrics) { _, updated in
                    resumeAutoFollow()
                    if let target = updated.activeLineIndex(at: player.elapsed) {
                        scrollToLine(target, proxy: proxy, animated: false)
                    }
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.06),
                            .init(color: .black, location: 0.90),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                if isUserScrolling, let target = activeIndex {
                    Button {
                        resumeAutoFollow()
                        scrollToLine(target, proxy: proxy, animated: !reduceMotion)
                    } label: {
                        Label(L10n.text("Follow lyrics"), systemImage: "text.line.first.and.arrowtriangle.forward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.ink3.opacity(0.94), in: Capsule())
                            .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                    }
                    .padding(.trailing, 20)
                    .padding(.bottom, 12)
                    .transition(.opacity)
                    .accessibilityIdentifier("nowPlaying.lyrics.sync")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func syncedLineButton(_ line: LyricsLine, isActive: Bool, proxy: ScrollViewProxy) -> some View {
        Button {
            resumeAutoFollow()
            scrollToLine(line.id, proxy: proxy, animated: !reduceMotion)
            if let start = line.startTime {
                Task { await player.seek(to: start) }
            }
        } label: {
            Text(line.text)
                .font(.system(size: syncedFontSize, weight: .bold))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(Theme.text)
                .opacity(isActive ? 1.0 : (isUserScrolling ? 0.68 : 0.36))
                .scaleEffect(isActive ? 1.02 : 1.0, anchor: .leading)
                .blur(radius: (!isActive && !isUserScrolling && !reduceMotion) ? 0.6 : 0)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isActive)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isUserScrolling)
        }
        .buttonStyle(.plain)
        .id(line.id)
        .accessibilityLabel(line.text)
        .accessibilityValue(isActive ? L10n.text("Current line") : "")
        .accessibilityHint(L10n.text("Jump to this line"))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityIdentifier("nowPlaying.lyrics.line.\(line.id)")
    }

    private func unsyncedLyricsView(_ trackLyrics: TrackLyrics) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.text("Unsynced lyrics"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("nowPlaying.lyrics.unsynced")
                ForEach(trackLyrics.lines) { line in
                    Text(line.text)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.text.opacity(0.92))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scrollToLine(_ lineID: Int, proxy: ScrollViewProxy, animated: Bool) {
        let anchor = UnitPoint(x: 0.5, y: 0.28)
        if animated {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(lineID, anchor: anchor)
            }
        } else {
            proxy.scrollTo(lineID, anchor: anchor)
        }
    }

    private func pauseAutoFollow() {
        resumeScrollTask?.cancel()
        isUserScrolling = true
        resumeScrollTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            isUserScrolling = false
        }
    }

    private func resumeAutoFollow() {
        resumeScrollTask?.cancel()
        resumeScrollTask = nil
        isUserScrolling = false
    }
}
