import SwiftUI
import JellyCore

struct MacPlaylistPicker: View {
    let selection: MacTrackSelection
    let workspace: MacWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Playlist?
    @State private var name = ""
    @State private var busy = false
    @State private var operation = UUID()
    @State private var requested = false
    @State private var creating = false
    @FocusState private var editingName: Bool

    var body: some View {
        let list = workspace.context.library.list(for: LibraryContent(kind: .playlists))
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.text("Add to Playlist")).font(.title2.bold())
            Text(L10n.text("Choose a playlist or create one.")).foregroundStyle(.secondary)
            List(selection: Binding(get: { selected?.id }, set: { id in
                selected = (0..<list.totalCount).compactMap { list.item(at: $0) }.compactMap {
                    if case .playlist(let p) = $0 { p } else { nil }
                }.first { $0.id == id }
            })) {
                ForEach(0..<list.totalCount, id: \.self) { index in
                    Group {
                        if case .playlist(let playlist)? = list.item(at: index) {
                            Text(playlist.name).tag(playlist.id)
                        } else { MacLoadingSlot(list: list, index: index) }
                    }.onAppear { list.willDisplay(index: index) }
                }
            }.accessibilityLabel(L10n.text("Playlists")).disabled(busy)
            if list.phase == .failed { Button(L10n.text("Retry loading playlists")) { list.retry() } }
            if list.phase == .loading { ProgressView(L10n.text("Loading playlists…")) }
            HStack {
                TextField(L10n.text("New playlist name"), text: $name).textFieldStyle(.roundedBorder).focused($editingName).disabled(busy)
                    .onSubmit { if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { request(create: true) } }
                Button(L10n.text("Create")) { request(create: true) }.disabled(busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = workspace.error { Text(error).foregroundStyle(.red).font(.callout) }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(L10n.text("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L10n.text("Add")) { request(create: false) }.keyboardShortcut(.defaultAction).disabled(busy || selected == nil)
            }
        }
        .padding(24).frame(width: 480, height: 470)
        .onAppear { list.loadIfNeeded() }
        .onChange(of: editingName) { _, now in workspace.isEditingText = now }
        .onDisappear { workspace.isEditingText = false }
        .task(id: operation) {
            guard requested else { return }
            busy = true
            let success: Bool
            if creating { success = await workspace.createPlaylist(selection, name: name) }
            else if let selected { success = await workspace.addToPlaylist(selection, playlist: selected) }
            else { success = false }
            busy = false
            if success { dismiss() }
        }
    }
    private func request(create: Bool) { workspace.error = nil; creating = create; requested = true; operation = UUID() }
}

struct MacPlaylistPresentation: ViewModifier {
    let workspace: MacWorkspace
    let fromExpanded: Bool
    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { workspace.playlistSelection != nil && workspace.showsExpanded == fromExpanded },
                                          set: { if !$0 { workspace.playlistSelection = nil } })) {
            if let selection = workspace.playlistSelection { MacPlaylistPicker(selection: selection, workspace: workspace) }
        }
    }
}
