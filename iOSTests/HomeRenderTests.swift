#if DEBUG
import SwiftUI
import UIKit
import Testing
import JellyCore
@testable import JellyBeat

/// Includes the disk read and first UIKit/SwiftUI layout/draw, rather than measuring an already loaded array.
@MainActor @Test func aWarmHomeCanDrawItsFirstFrameInUnderOneSecond() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = FileHomeSnapshotStore(fileURL: directory.appendingPathComponent("home.json"))
    var feed = HomePreviewData.snapshot
    let cover = feed.recentlyPlayed[0].image
    feed.recentlyPlayed = (0..<12).map { index in
        Track(id: index == 0 ? "low-tide" : "song-\(index)", title: "Fictional track \(index)",
              artistName: "Fictional Artist", duration: 222, image: cover)
    }
    feed.recentlyAdded = (0..<12).map { Album(id: "new-\($0)", title: "New album \($0)", artistName: "Fictional Artist", image: cover) }
    feed.favorites = (0..<16).map { .track(Track(id: "favorite-\($0)", title: "Favorite \($0)", artistName: "Fictional Artist", image: cover)) }
    feed.artists = (0..<6).map { Artist(id: "top-\($0)", name: "Top \($0)", image: cover) }
    feed.mixes = (0..<6).map { Artist(id: "artist-\($0)", name: "Artist \($0)", image: cover) }
    feed.randomAlbums = (0..<12).map { Album(id: "random-\($0)", title: "Album \($0)", artistName: "Fictional Artist", image: cover) }
    store.save(feed)
    let artwork = ComponentPreviewData.artwork
    for image in HomePreviewData.snapshot.recentlyPlayed.compactMap(\.image) {
        _ = await artwork.image(for: image, width: 600)
    }
    // The host app may not have connected its window scene yet (a freshly cloned simulator): wait for it, outside the timing.
    let scene = try await connectedWindowScene()
    var requestedNetwork = false
    let start = ContinuousClock.now
    let model = HomeModel(store: store) {
        requestedNetwork = true
        throw LibraryError.unreachable(.notConnectedToInternet)
    }
    let controller = UIHostingController(rootView: HomeView(model: model, player: ShellPreview.player(queued: false),
                                                           isStartingPlayback: false, playbackError: nil, play: { _ in })
        .environment(\.artworkStore, artwork).jellyBeatTheme())
    let window = UIWindow(windowScene: scene)
    defer { window.isHidden = true }
    window.rootViewController = controller
    window.makeKeyAndVisible()
    controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
    controller.view.layoutIfNeeded()
    let rendered = UIGraphicsImageRenderer(size: CGSize(width: 390, height: 844)).image { _ in
        controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
    }
    let elapsed = ContinuousClock.now - start
    #expect(model.snapshot?.recentlyPlayed.first?.id == "low-tide")
    #expect(rendered.size.width == 390 && !requestedNetwork)
    #expect(elapsed < .seconds(1), "warm cache through first Home draw took \(elapsed)")
    print("Warm Home disk cache + first frame: \(elapsed)")
}
#endif

/// Polls (no fixed sleep) until the host app has a window scene; fails after 10 seconds.
@MainActor private func connectedWindowScene() async throws -> UIWindowScene {
    let deadline = ContinuousClock.now + .seconds(10)
    while ContinuousClock.now < deadline {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first { return scene }
        try await Task.sleep(for: .milliseconds(50))
    }
    return try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
                        "the host app never connected a window scene")
}
