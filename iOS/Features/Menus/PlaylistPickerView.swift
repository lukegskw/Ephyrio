import SwiftUI
import JellyCore

/// "Add to playlist": your playlists, newest work first is the server's order (by name), and a row to make a new one.
struct PlaylistPickerView: View {
    let source: PlaylistSource
    let editor: PlaylistEditor
    let details: DetailsProvider
    /// Called with the playlist's name once the songs were added, so the shell can say so.
    let done: (String) -> Void
    let cancel: () -> Void

    @State private var playlists: [Playlist]?
    @State private var failed = false
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            Group {
                if let playlists {
                    List {
                        Button { naming = true } label: { Label(L10n.text("New playlist…"), systemImage: "plus.circle.fill").foregroundStyle(Theme.accent) }
                            .accessibilityIdentifier("playlistPicker.new")
                            .listRowBackground(Theme.ink)
                        ForEach(playlists) { playlist in
                            Button { add(to: playlist) } label: {
                                LibraryRow(playlist: playlist)
                            }
                            .accessibilityLabel(L10n.text("Add to \(playlist.name)"))
                            .accessibilityValue(playlist.trackCount.map { L10n.text("\($0) songs") } ?? "")
                            .accessibilityIdentifier("playlistPicker.row.\(playlist.id)")
                            .listRowBackground(Theme.ink)
                            .listRowSeparatorTint(Theme.line)
                        }
                        if let errorText {
                            Text(errorText).font(.footnote).foregroundStyle(.red).listRowBackground(Theme.ink)
                                .accessibilityIdentifier("playlistPicker.error")
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .disabled(isWorking)
                } else if failed {
                    ContentUnavailableView {
                        Label(L10n.text("Couldn't load your playlists"), systemImage: "wifi.exclamationmark")
                    } actions: {
                        Button(L10n.text("Retry")) { Task { await load() } }.jellyProminentButton()
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.ink)
            .navigationTitle(L10n.text("Add to playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.text("Cancel"), action: cancel).accessibilityIdentifier("playlistPicker.cancel") } }
            .alert(L10n.text("New playlist"), isPresented: $naming) {
                TextField(L10n.text("Name"), text: $newName)
                Button(L10n.text("Create")) { create() }
                Button(L10n.text("Cancel"), role: .cancel) { newName = "" }
            }
        }
        .task { await load() }
        .accessibilityIdentifier("playlistPicker")
    }

    private func load() async {
        failed = false
        do { playlists = try await editor.playlists() } catch { failed = true }
    }

    private func tracks() async throws -> [Track] {
        switch source {
        case .tracks(let tracks): tracks
        case .album(let album): try await details.albumTracks(album)
        }
    }

    private func add(to playlist: Playlist) {
        run { songs in
            try await editor.add(playlist, songs)
            return playlist.name
        }
    }

    private func create() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        newName = ""
        guard !name.isEmpty else { return }
        run { songs in try await editor.create(name, songs).name }
    }

    private func run(_ work: @escaping ([Track]) async throws -> String) {
        guard !isWorking else { return }
        isWorking = true
        errorText = nil
        Task { @MainActor in
            defer { isWorking = false }
            do {
                let name = try await work(try await tracks())
                done(name)
            } catch {
                errorText = L10n.text("Couldn't add the songs. Check your connection and try again.")
            }
        }
    }
}
