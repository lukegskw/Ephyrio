#if DEBUG
import SwiftUI
import JellyCore

/// Temporary developer aid, compiled into DEBUG builds only: lets you start real music from the server to check
/// the audio session (lock screen, interruptions, headphones) before the library screens exist (Phase 3).
/// Delete it when the real player UI lands (P3.1/P3.7).
struct DebugPlayerPanel: View {
    @State private var status = ""
    @State private var isLoading = false

    private var environment: AppEnvironment { .shared }
    private var player: PlayerEngine { environment.player }

    var body: some View {
        VStack(spacing: 12) {
            Text("Developer player").font(.headline)

            Button(isLoading ? "Loading…" : "Play 5 random tracks") { Task { await playRandom() } }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading)

            if let track = player.currentTrack {
                VStack(spacing: 2) {
                    Text(track.title).font(.subheadline.bold())
                    Text(track.artistName).font(.footnote).foregroundStyle(.secondary)
                    Text("\(Self.clock(player.elapsed)) / \(Self.clock(player.duration))" + (player.isBuffering ? "  · buffering" : ""))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 24) {
                    Button { player.previous() } label: { Image(systemName: "backward.fill") }
                    Button { player.togglePlayPause() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                    Button { player.next() } label: { Image(systemName: "forward.fill") }
                }
                .buttonStyle(.bordered)
                // Lets you finish a track in seconds, to check that the server counts the play.
                Button("Jump to 5 s before the end") { Task { await player.seek(to: max(player.duration - 5, 0)) } }
                    .font(.footnote)
                    .buttonStyle(.borderless)
            }

            if let error = player.error {
                Text(error.message).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            if !status.isEmpty {
                Text(status).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding()
    }

    private func playRandom() async {
        guard let library = environment.libraryClient() else { status = "Not signed in."; return }
        isLoading = true
        defer { isLoading = false }
        do {
            let tracks = try await library.randomTracks(limit: 5)
            guard !tracks.isEmpty else { status = "The library has no tracks."; return }
            status = ""
            player.play(tracks)
        } catch {
            status = "Could not load tracks: \(error)"
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
#endif
