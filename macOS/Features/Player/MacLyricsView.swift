import SwiftUI
import JellyCore

/// Synced and plain-text lyrics view for the macOS trailing inspector and expanded Now Playing sheet.
struct MacLyricsView: View {
    let workspace: MacWorkspace
    var compact: Bool = true
    var close: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUserScrolling = false
    @State private var resumeScrollTask: Task<Void, Never>?

    private var player: PlayerEngine { workspace.player }
    private var lyrics: LyricsModel { workspace.lyrics }

    var body: some View {
        VStack(spacing: 0) {
            if let close {
                HStack {
                    Text(L10n.text("Lyrics"))
                        .font(.headline)
                        .accessibilityIdentifier("mac.lyrics.title")
                    Spacer()
                    Button(L10n.text("Close"), systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                .padding(16)
                Divider()
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(compact ? Theme.ink2 : Color.clear)
        .accessibilityIdentifier("mac.lyrics.view")
        .task(id: player.currentTrack?.id) {
            if let id = player.currentTrack?.id {
                lyrics.load(for: id)
            }
        }
        .onDisappear {
            resumeScrollTask?.cancel()
            resumeScrollTask = nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch lyrics.state {
        case .idle, .loading:
            VStack(spacing: 12) {
                ProgressView()
                Text(L10n.text("Loading lyrics…"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .unavailable:
            ContentUnavailableView(
                L10n.text("No lyrics available"),
                systemImage: "quote.bubble",
                description: Text(L10n.text("Lyrics from your Jellyfin server appear here when available."))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(_, let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(Theme.gold)
                    .accessibilityHidden(true)
                Text(L10n.key(message))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                Button(L10n.text("Retry")) {
                    lyrics.retry()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }
            .padding(24)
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
        let fontSize: CGFloat = compact ? 18 : 24
        return ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 14 : 20) {
                        ForEach(trackLyrics.lines) { line in
                            let isActive = activeIndex == line.id
                            Button {
                                resumeAutoFollow()
                                scrollToLine(line.id, proxy: proxy, animated: !reduceMotion)
                                workspace.seekToLyricLine(line)
                            } label: {
                                Text(line.text)
                                    .font(.system(size: fontSize, weight: .bold))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .foregroundStyle(Theme.text)
                                    .opacity(isActive ? 1.0 : (isUserScrolling ? 0.72 : 0.40))
                                    .scaleEffect(isActive ? 1.02 : 1.0, anchor: .leading)
                                    .padding(.vertical, 2)
                                    .contentShape(Rectangle())
                                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isActive)
                            }
                            .buttonStyle(.plain)
                            .id(line.id)
                            .accessibilityLabel(line.text)
                            .accessibilityValue(isActive ? L10n.text("Current line") : "")
                            .accessibilityHint(L10n.text("Jump to this line"))
                            .accessibilityIdentifier("mac.lyrics.line.\(line.id)")
                        }
                    }
                    .padding(compact ? 18 : 28)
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

                if isUserScrolling, let target = activeIndex {
                    Button {
                        resumeAutoFollow()
                        scrollToLine(target, proxy: proxy, animated: !reduceMotion)
                    } label: {
                        Label(L10n.text("Follow lyrics"), systemImage: "text.line.first.and.arrowtriangle.forward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Theme.ink3.opacity(0.95), in: Capsule())
                            .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                    .accessibilityIdentifier("mac.lyrics.sync")
                }
            }
        }
    }

    private func unsyncedList(_ trackLyrics: TrackLyrics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.text("Unsynced lyrics"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                ForEach(trackLyrics.lines) { line in
                    Text(line.text)
                        .font(compact ? .body.weight(.medium) : .title3.weight(.semibold))
                        .foregroundStyle(Theme.text.opacity(0.92))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(compact ? 18 : 28)
        }
    }

    private func scrollToLine(_ lineID: Int, proxy: ScrollViewProxy, animated: Bool) {
        let anchor = UnitPoint(x: 0.5, y: 0.28)
        if animated {
            withAnimation(.easeInOut(duration: 0.3)) {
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
