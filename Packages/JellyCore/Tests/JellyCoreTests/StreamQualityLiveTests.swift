import Foundation
import Testing
@testable import JellyCore

/// Opt-in and read-only: asks the real server for the same song at the original quality and capped at 96 kbps and prints
/// how the server answered each time (direct file or an HLS transcode), so the Settings > Streaming quality choice can
/// be checked without relying on what a dashboard shows. Stream addresses are never printed (they hold the token).
/// `JELLYBEAT_LIVE_URL=http://your-server:8096 swift test --package-path Packages/JellyCore --filter streamQualityAgainstRealServer`
@MainActor @Suite struct StreamQualityLiveTests {
    private struct Answer {
        let status: Int
        let contentType: String
        let contentRange: String?
        let bytes: Int
        let text: String
        var isHLS: Bool { contentType.lowercased().contains("mpegurl") || text.hasPrefix("#EXTM3U") }
    }

    private func fetch(_ url: URL) async throws -> Answer {
        var request = URLRequest(url: url)
        request.setValue("bytes=0-4095", forHTTPHeaderField: "Range")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = try #require(response as? HTTPURLResponse)
        return Answer(status: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type") ?? "?",
                      contentRange: http.value(forHTTPHeaderField: "Content-Range"), bytes: data.count,
                      text: String(decoding: data.prefix(600), as: UTF8.self))
    }

    @Test(.enabled(if: liveServerAddress != nil, "set JELLYBEAT_LIVE_URL to run against a real server"), .timeLimit(.minutes(5)))
    func streamQualityAgainstRealServer() async throws {
        let address = try #require(liveServerAddress)
        let discovered = try await ServerDiscovery().discover(address)
        let store = InMemorySecretStore()
        let client = try DeviceIdentity.clientInfo(store: store, deviceName: "JellyBeat quality test")
        let auth = AuthService(store: store, client: client)
        let challenge = try await auth.startQuickConnect(on: discovered.url)
        print("\n[live] Quick Connect code: \(challenge.code)  (approve it in Jellyfin; 2 minutes)\n")
        let session = try await auth.completeQuickConnect(challenge, pollInterval: .seconds(2), timeout: .seconds(120))
        defer { Task { await auth.signOut() } }
        let library = LibraryClient(session: session, client: client)

        let entries = try await library.libraryPage(LibraryContent(kind: .tracks), startIndex: 200, limit: 5).items
        let tracks = entries.compactMap { entry -> Track? in if case .track(let track)? = entry { track } else { nil } }
        try #require(!tracks.isEmpty, "the library needs a song")
        let builder = StreamURLBuilder(session: session, deviceID: client.deviceId)

        for track in tracks.prefix(2) {
            print("[live] song container \(track.container ?? "?"), \(Int(track.duration)) s")
            var kinds: [StreamQuality: Bool] = [:]
            for quality in [StreamQuality.original, .kbps192, .kbps96] {
                let url = try #require(builder.url(forTrack: track.id, quality: quality))
                let answer = try await fetch(url)
                kinds[quality] = answer.isHLS
                var line = "[live]   \(quality.displayLabel): HTTP \(answer.status), \(answer.contentType)"
                if let range = answer.contentRange { line += ", range \(range)" }
                line += answer.isHLS ? " -> HLS transcode" : " -> the file itself"
                if answer.isHLS, let bandwidth = answer.text.split(separator: "\n").first(where: { $0.contains("BANDWIDTH") }) {
                    line += " (\(bandwidth.prefix(80)))"
                }
                print(line)
                #expect([200, 206].contains(answer.status), "\(quality.displayLabel): the server refused (\(answer.status))")
            }
            #expect(kinds[.original] != nil)
        }
        print("[live] done; signing out.")
    }
}

private extension StreamQuality {
    var displayLabel: String { self == .original ? "original " : "\(rawValue) kbps" }
}
