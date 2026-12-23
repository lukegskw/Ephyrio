import SwiftUI
import JellyCore

/// Downloads on this Mac: quality for new jobs, saved collections, and the per-song transfer list.
struct MacDownloadsView: View {
    let workspace: MacWorkspace

    var body: some View {
        if let manager = workspace.context.downloads {
            MacDownloadsContent(workspace: workspace, manager: manager)
        } else {
            ContentUnavailableView(L10n.text("No downloads"), systemImage: "arrow.down.circle",
                                   description: Text(L10n.text("Download music from a song, album, artist or playlist menu.")))
        }
    }
}

private struct MacDownloadsContent: View {
    let workspace: MacWorkspace
    let manager: DownloadManager
    @State private var confirmsRemoval = false

    var body: some View {
        let available = manager.availability
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(available: available)
                if let issue = manager.issue { issueBanner(issue) }
                if !manager.collections.isEmpty { collectionsSection(available: available) }
                tracksSection(available: available)
            }
            .padding(24)
        }
        .confirmationDialog(L10n.text("Remove all downloaded music from this Mac?"), isPresented: $confirmsRemoval,
                            titleVisibility: .visible) {
            Button(L10n.text("Remove downloads"), role: .destructive) { manager.removeAll() }
        }
        .task { await manager.refreshAvailability() }
    }

    @ViewBuilder
    private func header(available: DownloadAvailability) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !available.tracks.isEmpty || !manager.records.isEmpty || manager.issue != nil {
                HStack(spacing: 12) {
                    if !available.tracks.isEmpty {
                        Button(L10n.text("Play downloaded music"), systemImage: "play.fill") {
                            workspace.start(.tracks(manager.readyTracks, startingAt: 0, shuffled: false))
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("mac.downloads.playAll")
                    }
                    if !manager.records.isEmpty || manager.issue != nil {
                        Button(L10n.text("Remove all downloads"), role: .destructive) { confirmsRemoval = true }
                            .accessibilityIdentifier("mac.downloads.removeAll")
                    }
                }
            }
            Text(L10n.text("\(manager.storedBytes.formatted(.byteCount(style: .file).locale(AppLanguageSettings.shared.locale))) downloaded"))
                .font(.callout).foregroundStyle(.secondary)
            if let streaming = workspace.context.streaming {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(L10n.text("Download quality"), selection: Binding(
                        get: { streaming.downloadQuality },
                        set: { streaming.setDownloadQuality($0) })) {
                        ForEach(StreamQuality.allCases, id: \.self) { quality in
                            Text(quality.displayName).tag(quality)
                        }
                    }
                    .frame(maxWidth: 340, alignment: .leading)
                    .accessibilityIdentifier("mac.downloads.quality")
                    Text(L10n.text("Applies to new downloads. Existing files stay unchanged."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func issueBanner(_ issue: String) -> some View {
        HStack(spacing: 12) {
            Label(L10n.key(issue), systemImage: "exclamationmark.circle").foregroundStyle(Theme.gold)
            Spacer()
            Button(L10n.text("Retry restoring downloads")) { Task { await manager.restoreSavedDownloads() } }
        }
        .padding(12)
        .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func collectionsSection(available: DownloadAvailability) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Collections")).font(.title2.bold())
            ForEach(manager.collections) { collection in
                let offline = collection.tracks.filter { available.trackIDs.contains($0.id) }
                let hasMissing = offline.count < collection.tracks.count
                let hasActive = manager.hasActiveDownloads(in: collection)
                VStack(alignment: .leading, spacing: 6) {
                    Text(collection.title).font(.headline)
                    Text(L10n.text("\(offline.count) of \(collection.tracks.count) tracks available offline"))
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button(L10n.text("Play"), systemImage: "play.fill") {
                            workspace.start(.tracks(offline, startingAt: 0, shuffled: false))
                        }
                        .disabled(offline.isEmpty)
                        if hasMissing && !hasActive {
                            Button(L10n.text("Download missing tracks"), systemImage: "arrow.down.circle") {
                                manager.enqueue(collection.tracks, collection: collection)
                            }
                        }
                        if hasActive {
                            Button(L10n.text("Cancel collection download"), systemImage: "xmark.circle") {
                                manager.cancelCollection(collection.id)
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("mac.downloads.collection.\(collection.id)")
            }
        }
    }

    @ViewBuilder
    private func tracksSection(available: DownloadAvailability) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Tracks")).font(.title2.bold())
            if manager.isRestoring {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(L10n.text("Restoring downloads…"))
                        .foregroundStyle(.secondary)
                }
            }
            if manager.records.isEmpty && !manager.isRestoring {
                Text(L10n.text("Download music from a song, album, artist or playlist menu."))
                    .foregroundStyle(.secondary)
            }
            ForEach(manager.records) { record in
                let isAvailable = available.trackIDs.contains(record.track.id)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        let ready = manager.readyTracks
                        guard let index = ready.firstIndex(where: { $0.id == record.track.id }) else { return }
                        workspace.start(.tracks(ready, startingAt: index, shuffled: false))
                    } label: {
                        TrackRow(track: record.track, isCurrent: workspace.player.currentTrack?.id == record.track.id,
                                 isPlaying: workspace.player.isPlaying)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isAvailable)
                    switch record.state {
                    case .queued, .downloading:
                        if let progress = record.progress {
                            ProgressView(value: progress)
                                .accessibilityLabel(L10n.text("Download of \(record.track.title)"))
                        }
                        HStack {
                            Text(record.state == .queued ? L10n.text("Queued") : L10n.text("Downloading…"))
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(L10n.text("Cancel")) { manager.cancel(record.id) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(L10n.text("Cancel download of \(record.track.title)"))
                                .accessibilityIdentifier("mac.downloads.cancel.\(record.track.id)")
                        }
                    case .failed, .cancelled:
                        HStack {
                            Text(record.message.map { L10n.key($0) } ?? L10n.text("Cancelled"))
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(L10n.text("Retry")) { manager.retry(record.id) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(L10n.text("Retry download of \(record.track.title)"))
                                .accessibilityIdentifier("mac.downloads.retry.\(record.track.id)")
                        }
                    case .complete:
                        HStack {
                            Label(isAvailable ? L10n.text("Available offline") : L10n.text("File missing — download again"),
                                  systemImage: isAvailable ? "checkmark.circle" : "exclamationmark.circle")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if !isAvailable {
                                Button(L10n.text("Download again")) { manager.retry(record.id) }
                                    .buttonStyle(.borderless)
                            }
                            Button(L10n.text("Remove"), role: .destructive) { manager.remove(record.id) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(L10n.text("Remove download"))
                                .accessibilityIdentifier("mac.downloads.remove.\(record.track.id)")
                        }
                    }
                }
                .padding(12)
                .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 10))
                .contextMenu {
                    Button(L10n.text("Remove download"), role: .destructive) { manager.remove(record.id) }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }
}
