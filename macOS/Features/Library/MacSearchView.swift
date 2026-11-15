import SwiftUI
import JellyCore

struct MacSearchView: View {
    let workspace: MacWorkspace
    @FocusState private var focused: Bool
    private var model: SearchModel { workspace.context.search }
    var body: some View {
        VStack(spacing: 0) {
            TextField(L10n.text("Search songs, albums, artists and playlists"), text: Binding(get: { model.query }, set: { model.setQuery($0) }))
                .textFieldStyle(.roundedBorder).controlSize(.large).padding(20)
                .focused($focused).onSubmit { model.submit() }
                .accessibilityIdentifier("mac.search.field")
            if model.phase == .searching { ProgressView().controlSize(.small) }
            if model.phase == .failed {
                ContentUnavailableView {
                    Label(L10n.text("Couldn't search your music"), systemImage: "wifi.exclamationmark")
                } actions: { Button(L10n.text("Retry")) { model.retry() } }
            } else if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                List {
                    Section(L10n.text("Recent searches")) {
                        ForEach(model.recents, id: \.self) { term in
                            HStack {
                                Button(term) { model.useRecent(term) }.buttonStyle(.plain)
                                Spacer()
                                Button(L10n.text("Remove"), systemImage: "xmark") { model.removeRecent(term) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                            }
                        }
                        if model.recents.isEmpty { Text(L10n.text("Search your Jellyfin library.")).foregroundStyle(.secondary) }
                    }
                }.listStyle(.inset)
            } else if model.phase == .results && model.results.isEmpty {
                ContentUnavailableView.search(text: model.query)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if model.results.failedKinds > 0 {
                            HStack { Text(L10n.text("Some results couldn't load.")); Button(L10n.text("Retry")) { model.retry() } }.foregroundStyle(.secondary)
                        }
                        group(L10n.text("Songs"), items: model.results.tracks.map(LibraryEntry.track))
                        group(L10n.text("Albums"), items: model.results.albums.map(LibraryEntry.album))
                        group(L10n.text("Artists"), items: model.results.artists.map(LibraryEntry.artist))
                        group(L10n.text("Playlists"), items: model.results.playlists.map(LibraryEntry.playlist))
                    }.padding(24)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { focused = true }
        .onChange(of: workspace.searchFocusRequest) { _, _ in focused = true }
        .onChange(of: focused) { _, now in workspace.isEditingText = now }
        .onDisappear { workspace.isEditingText = false }
    }
    @ViewBuilder private func group(_ title: String, items: [LibraryEntry]) -> some View {
        if !items.isEmpty {
            Text(title).font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 210), spacing: 20)], spacing: 20) {
                ForEach(items) { MacEntryCard(item: $0, workspace: workspace, remembersSearch: true) }
            }
        }
    }
}
