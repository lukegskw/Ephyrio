import SwiftUI
import JellyCore

struct DownloadsView: View {
    @Bindable var manager: DownloadManager
    let player: PlayerEngine
    let play: (PlaybackRequest) -> Void
    var streaming: StreamingSettingsModel? = nil
    @State private var confirmsRemoval = false
    @AppStorage("downloads.allowsCellular") private var allowsCellular = false

    @ViewBuilder
    private func collectionLink(_ collection: DownloadCollection, collectionTracks: [Track], hasMissing: Bool, hasActive: Bool) -> some View {
        let link = NavigationLink {
            List(Array(collectionTracks.enumerated()), id: \.offset) { index, track in
                Button { play(.tracks(collectionTracks, startingAt: index, shuffled: false)) } label: {
                    TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id, isPlaying: player.isPlaying)
                }.buttonStyle(.plain).trackMenu(track)
            }.navigationTitle(collection.title)
        } label: {
            VStack(alignment: .leading) {
                Text(collection.title)
                Text(L10n.text("\(collectionTracks.count) of \(collection.tracks.count) tracks available offline")).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .contextMenu {
            if hasMissing && !hasActive {
                Button(L10n.text("Download missing tracks"), systemImage: "arrow.down.circle") { manager.enqueue(collection.tracks, collection: collection) }
            }
            if hasActive {
                Button(L10n.text("Cancel collection download"), systemImage: "xmark.circle") { manager.cancelCollection(collection.id) }
            }
        }
        if hasMissing && !hasActive {
            link.accessibilityAction(named: L10n.text("Download missing tracks")) { manager.enqueue(collection.tracks, collection: collection) }
        } else if hasActive {
            link.accessibilityAction(named: L10n.text("Cancel collection download")) { manager.cancelCollection(collection.id) }
        } else {
            link
        }
    }

    var body: some View {
        let available = manager.availability
        List {
            Section {
                if !available.tracks.isEmpty {
                    Button(L10n.text("Play downloaded music"), systemImage: "play.fill") {
                        play(.tracks(manager.readyTracks, startingAt: 0, shuffled: false))
                    }.accessibilityIdentifier("downloads.playAll")
                }
                Toggle(L10n.text("Download using cellular"), isOn: $allowsCellular)
                    .accessibilityIdentifier("downloads.cellular")
                if let streaming {
                    HStack(spacing: 12) {
                        Text(L10n.text("Download quality"))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Menu {
                            Picker(L10n.text("Download quality"), selection: Binding(
                                get: { streaming.downloadQuality },
                                set: { streaming.setDownloadQuality($0) })) {
                                ForEach(StreamQuality.allCases, id: \.self) { Text($0.displayName).tag($0) }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(streaming.downloadQuality.displayName)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(Theme.accent)
                        }
                        .layoutPriority(1)
                        .accessibilityLabel("\(L10n.text("Download quality")), \(streaming.downloadQuality.displayName)")
                        .accessibilityIdentifier("downloads.quality")
                    }
                }
                Text(L10n.text("\(manager.storedBytes.formatted(.byteCount(style: .file).locale(AppLanguageSettings.shared.locale))) downloaded"))
                    .font(.footnote).foregroundStyle(Theme.muted)
                if let issue = manager.issue {
                    Text(L10n.key(issue)).foregroundStyle(Theme.gold).accessibilityLabel(L10n.text("Download error: \(L10n.key(issue))"))
                    Button(L10n.text("Retry restoring downloads")) { Task { await manager.restoreSavedDownloads() } }
                }
            } footer: {
                if streaming != nil {
                    Text(L10n.text("Applies to new downloads. Existing files stay unchanged."))
                }
            }.listRowBackground(Theme.ink2)
            if !manager.collections.isEmpty {
                Section(L10n.text("Collections")) {
                    ForEach(manager.collections) { collection in
                        let collectionTracks = collection.tracks.filter { available.trackIDs.contains($0.id) }
                        let hasMissing = collectionTracks.count < collection.tracks.count
                        let hasActive = manager.hasActiveDownloads(in: collection)
                        collectionLink(collection, collectionTracks: collectionTracks, hasMissing: hasMissing, hasActive: hasActive)
                    }
                }.listRowBackground(Theme.ink2)
            }
            Section(L10n.text("Tracks")) {
                if manager.isRestoring {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(L10n.text("Restoring downloads…"))
                            .foregroundStyle(Theme.muted)
                    }
                }
                if manager.records.isEmpty && !manager.isRestoring {
                    Text(L10n.text("Download music from a song, album, artist or playlist menu.")).foregroundStyle(Theme.muted)
                }
                ForEach(manager.records) { record in
                    let isAvailable = available.trackIDs.contains(record.track.id)
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            let ready = manager.readyTracks
                            guard let index = ready.firstIndex(where: { $0.id == record.track.id }) else { return }
                            play(.tracks(ready, startingAt: index, shuffled: false))
                        } label: {
                            TrackRow(track: record.track, isCurrent: player.currentTrack?.id == record.track.id, isPlaying: player.isPlaying)
                        }.buttonStyle(.plain).disabled(!isAvailable)
                        switch record.state {
                        case .queued, .downloading:
                            if let progress = record.progress { ProgressView(value: progress).accessibilityLabel(L10n.text("Download of \(record.track.title)")) }
                            HStack {
                                Text(record.state == .queued ? L10n.text("Queued") : L10n.text("Downloading…")).font(.caption)
                                Spacer()
                                Button(L10n.text("Cancel")) { manager.cancel(record.id) }.buttonStyle(.borderless)
                                    .accessibilityLabel(L10n.text("Cancel download of \(record.track.title)")).accessibilityIdentifier("downloads.cancel.\(record.track.id)")
                            }
                        case .failed, .cancelled:
                            Text(record.message.map { L10n.key($0) } ?? L10n.text("Cancelled")).font(.caption).foregroundStyle(Theme.muted)
                            Button(L10n.text("Retry")) { manager.retry(record.id) }.buttonStyle(.borderless)
                                .accessibilityLabel(L10n.text("Retry download of \(record.track.title)")).accessibilityIdentifier("downloads.retry.\(record.track.id)")
                        case .complete:
                            Label(isAvailable ? L10n.text("Available offline") : L10n.text("File missing — download again"),
                                  systemImage: isAvailable ? "checkmark.circle" : "exclamationmark.circle")
                                .font(.caption).foregroundStyle(Theme.muted)
                            if !isAvailable { Button(L10n.text("Download again")) { manager.retry(record.id) } }
                        }
                    }.swipeActions { Button(L10n.text("Remove"), role: .destructive) { manager.remove(record.id) } }
                        .accessibilityElement(children: .contain)
                        .accessibilityAction(named: L10n.text("Remove download")) { manager.remove(record.id) }
                        .contextMenu { Button(L10n.text("Remove download"), role: .destructive) { manager.remove(record.id) } }
                }
            }.listRowBackground(Theme.ink2)
            if !manager.records.isEmpty || manager.issue != nil {
                Button(L10n.text("Remove all downloads"), role: .destructive) { confirmsRemoval = true }.listRowBackground(Theme.ink2)
            }
        }
        .scrollContentBackground(.hidden)
        .confirmationDialog(L10n.text("Remove all downloaded music from this iPhone?"), isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button(L10n.text("Remove downloads"), role: .destructive) { manager.removeAll() }
        }
        .onAppear { manager.allowsCellular = allowsCellular }
        .task { await manager.refreshAvailability() }
        .onChange(of: allowsCellular) { _, value in manager.allowsCellular = value }
    }
}
