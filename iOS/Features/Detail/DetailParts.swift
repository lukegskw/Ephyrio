import SwiftUI
import JellyCore
import Accessibility

enum DetailAction {
    case play
    /// Shuffle for albums and playlists, "radio" for artists.
    case secondary
    case playNext
    case addToQueue
}

/// The top of an album, artist or playlist: cover, title, a line of detail and the action buttons, over a faint wash of
/// the cover's dominant colour (graphite until the cover is known, then fading back to graphite at the bottom).
struct DetailHeader<Subtitle: View, Actions: View>: View {
    let image: ImageRef?
    var circular = false
    var placeholderSymbol = "music.note"
    let title: String
    let details: String
    @ViewBuilder var subtitle: () -> Subtitle
    @ViewBuilder var actions: () -> Actions

    @Environment(\.artworkStore) private var store
    @State private var wash: Color?

    var body: some View {
        VStack(spacing: 12) {
            ArtworkView(image: image, cornerRadius: circular ? 110 : 16, placeholderSymbol: placeholderSymbol, pixelWidth: 600)
                .frame(width: 220, height: 220)
                .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
                .padding(.bottom, 6)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("detail.title").accessibilityAddTraits(.isHeader)
            subtitle()
            if !details.isEmpty {
                Text(details).font(.footnote).foregroundStyle(Theme.muted).accessibilityIdentifier("detail.details")
            }
            actions().padding(.top, 8)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            LinearGradient(colors: [wash.map { $0.opacity(0.6) } ?? Theme.brandTint, Theme.ink], startPoint: .top, endPoint: .bottom)
                .frame(height: 440)
                .ignoresSafeArea(edges: .top)
                .accessibilityHidden(true)
        }
        .task(id: image) {
            wash = nil
            guard let image, let store else { return }
            wash = await store.washColor(for: image, width: 600).map(\.color)
        }
    }
}

/// Play, a second action, and a menu with "Play next" and "Add to queue". Disabled until there is something to play.
struct DetailActionBar: View {
    let isEnabled: Bool
    var secondaryTitle = L10n.text("Shuffle")
    var secondarySymbol = "shuffle"
    var secondaryIdentifier = "shuffle"
    var onDownload: (() -> Void)? = nil
    var downloadState: CollectionDownloadState = .notDownloaded
    let perform: (DetailAction) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { primaryButton; secondaryButton; moreButton }
            VStack(spacing: 12) { primaryButton; secondaryButton; moreButton }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
    }

    private var primaryButton: some View {
            Button { perform(.play) } label: {
                Label(L10n.text("Play"), systemImage: "play.fill").fontWeight(.semibold)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .foregroundStyle(Theme.onAccent).background(Theme.accent, in: Capsule())
            }
            .accessibilityIdentifier("detail.play")
    }
    private var secondaryButton: some View {
            Button { perform(.secondary) } label: {
                Label(secondaryTitle, systemImage: secondarySymbol).fontWeight(.semibold)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .foregroundStyle(Theme.text).background(Theme.ink3, in: Capsule())
            }
            .accessibilityIdentifier("detail.\(secondaryIdentifier)")
    }
    private var moreButton: some View {
            Menu {
                Button(L10n.text("Play next"), systemImage: "text.insert") { perform(.playNext) }
                    .accessibilityIdentifier("detail.playNext")
                Button(L10n.text("Add to queue"), systemImage: "text.append") { perform(.addToQueue) }
                    .accessibilityIdentifier("detail.addToQueue")
                if onDownload != nil {
                    switch downloadState {
                    case .downloaded:
                        Button {} label: { Label(L10n.text("Downloaded"), systemImage: "checkmark.circle.fill") }
                            .disabled(true)
                            .accessibilityIdentifier("detail.downloaded")
                    case .downloading(let completed, let total):
                        Button {} label: { Label(L10n.text("Downloading (\(completed)/\(total))"), systemImage: "arrow.down.circle") }
                            .disabled(true)
                            .accessibilityIdentifier("detail.downloading")
                    case .partial, .notDownloaded:
                        Button(L10n.text("Download"), systemImage: "arrow.down.circle") { onDownload?() }
                            .accessibilityIdentifier("detail.download")
                    }
                }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.bold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(Theme.text).background(Theme.ink3, in: Circle())
            }
            .accessibilityLabel(L10n.text("More"))
            .accessibilityIdentifier("detail.more")
    }
}

/// The songs of a detail screen, lazily built (a playlist can have thousands). Tapping a row plays from that song.
struct DetailTrackRows: View {
    let tracks: [Track]
    var showsArtwork = false
    var showsDiscs = false
    let player: PlayerEngine
    var removeFromPlaylist: ((Track) -> Void)? = nil
    let select: (Int) -> Void
    @Environment(\.downloadManager) private var downloads

    private enum Row: Identifiable {
        case disc(Int)
        case track(Int)
        var id: String {
            switch self {
            case .disc(let number): "disc-\(number)"
            case .track(let index): "track-\(index)"
            }
        }
    }

    private var rows: [Row] {
        let discs = Set(tracks.compactMap(\.discNumber))
        guard showsDiscs, discs.count > 1 else { return tracks.indices.map(Row.track) }
        var result: [Row] = []
        var current: Int?
        for index in tracks.indices {
            let disc = tracks[index].discNumber ?? 1
            if disc != current { result.append(.disc(disc)); current = disc }
            result.append(.track(index))
        }
        return result
    }

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(rows) { row in
                switch row {
                case .disc(let number):
                    Text(L10n.text("Disc \(number)"))
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 4)
                case .track(let index):
                    let track = tracks[index]
                    VStack(spacing: 0) {
                        Button { select(index) } label: {
                            TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id,
                                     isPlaying: player.isPlaying, showsArtwork: showsArtwork,
                                     isDownloaded: downloads?.isTrackDownloaded(track.id) ?? false)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)
                        .accessibilityLabel(L10n.text("Play \(track.title) by \(track.artistName)"))
                        .accessibilityIdentifier("detail.track.\(index)")
                        .contextMenu {
                            TrackMenuItems(track: track)
                            if let removeFromPlaylist, let entryID = track.playlistItemID, !entryID.isEmpty {
                                Button(role: .destructive) { removeFromPlaylist(track) } label: {
                                    Label(L10n.text("Remove from playlist"), systemImage: "minus.circle")
                                }
                            }
                        }
                        Rectangle().fill(Theme.line).frame(height: 0.5).padding(.leading, showsArtwork ? 80 : 56)
                    }
                }
            }
        }
    }
}

/// A short confirmation ("Added to queue") that fades by itself.
struct ActionToast: ViewModifier {
    @Binding var message: String?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var bottomPadding: CGFloat = 16

    /// Long enough to read. UI tests (the DEBUG preview shell) keep it longer: they only look once the app is idle, and
    /// a 2 s message can be gone by then.
    private static var visibleFor: Duration {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-shell") { return .seconds(8) }
        #endif
        return .seconds(2)
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Theme.ink3, in: Capsule())
                        .overlay { Capsule().strokeBorder(Theme.line, lineWidth: 1) }
                        .padding(.bottom, bottomPadding)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .accessibilityIdentifier("detail.toast")
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: message)
            .sensoryFeedback(.success, trigger: message) { _, new in new != nil }
            .task(id: message) {
                guard let message else { return }
                AccessibilityNotification.Announcement(message).post()
                try? await Task.sleep(for: voiceOver ? .seconds(8) : Self.visibleFor)
                if !Task.isCancelled { self.message = nil }
            }
    }
}

extension View {
    func actionToast(_ message: Binding<String?>, bottomPadding: CGFloat = 16) -> some View {
        modifier(ActionToast(message: message, bottomPadding: bottomPadding))
    }
}

/// "43 min" or "1 hr 5 min".
@MainActor func detailDuration(_ seconds: TimeInterval) -> String {
    Duration.seconds(max(seconds, 0)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(AppLanguageSettings.shared.locale))
}

@MainActor func songsCount(_ count: Int) -> String { L10n.text("\(count) songs") }

/// The loading, empty and failed states shared by the detail screens.
struct DetailStatus: View {
    enum Kind { case loading, failed(retry: () -> Void), empty(title: String, symbol: String, text: String) }
    let kind: Kind

    var body: some View {
        switch kind {
        case .loading:
            ProgressView(L10n.text("Loading…")).frame(maxWidth: .infinity).padding(.vertical, 40)
        case .failed(let retry):
            ContentUnavailableView {
                Label(L10n.text("Couldn't load this"), systemImage: "wifi.exclamationmark")
            } description: {
                Text(L10n.text("Check your connection and try again."))
            } actions: {
                Button(L10n.text("Retry"), action: retry).jellyProminentButton().accessibilityIdentifier("detail.retry")
            }
            .padding(.vertical, 20)
        case .empty(let title, let symbol, let text):
            ContentUnavailableView(title, systemImage: symbol, description: Text(text))
                .padding(.vertical, 20)
                .accessibilityIdentifier("detail.empty")
        }
    }
}
