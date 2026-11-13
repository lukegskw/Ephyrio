import Foundation
import SwiftUI
import UIKit
import Testing
import JellyCore
@testable import JellyBeat

@MainActor
private func coverData() -> Data {
    UIGraphicsImageRenderer(size: CGSize(width: 20, height: 10)).pngData { context in
        UIColor.green.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 10))
    }
}

@MainActor
private final class ImageGate {
    var widths: [Int] = []
    var continuations: [CheckedContinuation<Data?, Never>] = []
    var maximumSuspendedRequests = 2

    func load(_ image: ImageRef, width: Int) async -> Data? {
        widths.append(width)
        // A cache/deduplication regression must fail assertions without stranding an unexpected extra request.
        if widths.count > maximumSuspendedRequests { return coverData() }
        return await withCheckedContinuation { continuations.append($0) }
    }

    func finish(_ index: Int, data: Data?) { continuations[index].resume(returning: data) }
}

@MainActor
private func eventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    return condition()
}

@Suite @MainActor
struct ArtworkImageStoreTests {
    @Test func carPlayAndSwiftUICoversShareTheDecodedCache() async {
        var calls = 0
        let data = coverData()
        let store = ArtworkImageStore { _, _ in calls += 1; return data }
        let image = ImageRef(itemID: "carplay-shared")
        let phone = await store.image(for: image, width: 128)
        let car = await store.uiImage(for: image, width: 128)
        #expect(phone != nil && car != nil)
        #expect(car?.cgImage?.width == UIImage(data: data)?.cgImage?.width)
        #expect(calls == 1)
        store.clear()
        _ = await store.uiImage(for: image, width: 128)
        #expect(calls == 2)
    }

    @Test func aDecodedCoverIsReusedAndTagsAndSizesHaveSeparateEntries() async {
        var calls: [ImageRef] = []
        let data = coverData()
        let store = ArtworkImageStore { image, _ in calls.append(image); return data }
        let original = ImageRef(itemID: "album", tag: "v1")

        let first = await store.image(for: original, width: 300)
        let cached = await store.image(for: original, width: 300)
        #expect(first != nil && cached != nil)
        #expect(store.cachedImage(for: original, width: 300) != nil)
        #expect(calls.count == 1)
        _ = await store.image(for: ImageRef(itemID: "album", tag: "v2"), width: 300)
        _ = await store.image(for: original, width: 600)
        #expect(calls.count == 3, "new tags and requested sizes must not reuse an old image")
    }

    @Test func simultaneousViewsShareOneDownload() async {
        let gate = ImageGate()
        let store = ArtworkImageStore(load: gate.load)
        let image = ImageRef(itemID: "shared-album")
        var entered = 0
        let first = Task { entered += 1; return await store.image(for: image, width: 300) }
        let second = Task { entered += 1; return await store.image(for: image, width: 300) }
        #expect(await eventually { entered == 2 && !gate.continuations.isEmpty })
        #expect(gate.widths.count == 1)
        // Finish every request even on a regression, so a failing test cannot strand a task.
        for index in gate.continuations.indices { gate.finish(index, data: coverData()) }
        let results = await (first.value, second.value)
        #expect(results.0 != nil && results.1 != nil)
    }

    @Test func clearRejectsALateCoverAndDoesNotRemoveANewerRequest() async {
        let gate = ImageGate()
        let store = ArtworkImageStore(load: gate.load)
        let image = ImageRef(itemID: "late-album")
        let old = Task { await store.image(for: image, width: 300) }
        #expect(await eventually { gate.continuations.count == 1 })
        store.clear()
        let fresh = Task { await store.image(for: image, width: 300) }
        #expect(await eventually { gate.continuations.count == 2 })
        gate.finish(0, data: coverData())
        #expect(await old.value == nil, "a cancelled session must not deliver stale artwork")

        var joined = false
        let joining = Task { joined = true; return await store.image(for: image, width: 300) }
        #expect(await eventually { joined })
        #expect(gate.widths.count == 2, "the old completion must not remove the new in-flight request")
        for index in gate.continuations.indices where index > 0 { gate.finish(index, data: coverData()) }
        let results = await (fresh.value, joining.value)
        #expect(results.0 != nil && results.1 != nil)
        #expect(store.cachedImage(for: image, width: 300) != nil)
        #expect(gate.widths.count == 2)
    }

    @Test func failuresAreNotCachedAndClearingDropsADecodedImage() async {
        var attempts = 0
        let data = coverData()
        let store = ArtworkImageStore { _, _ in
            attempts += 1
            switch attempts {
            case 1: return nil
            case 2: return Data("not an image".utf8)
            default: return data
            }
        }
        let image = ImageRef(itemID: "retry")
        #expect(await store.image(for: image, width: 300) == nil)
        #expect(await store.image(for: image, width: 300) == nil)
        #expect(await store.image(for: image, width: 300) != nil)
        store.clear()
        #expect(store.cachedImage(for: image, width: 300) == nil)
        #expect(await store.image(for: image, width: 300) != nil)
        #expect(attempts == 4)
    }

    @Test func differentSessionStoresDoNotShareDecodedImagesAndWidthsAreBounded() async {
        var widths: [Int] = []
        let data = coverData()
        let image = ImageRef(itemID: "same-id-on-two-servers")
        let first = ArtworkImageStore { _, width in widths.append(width); return data }
        let second = ArtworkImageStore { _, width in widths.append(width); return data }
        _ = await first.image(for: image, width: 300)
        _ = await second.image(for: image, width: 300)
        _ = await second.image(for: image, width: 0)
        _ = await second.image(for: image, width: 100_000)
        #expect(widths == [300, 300, 1, 1_600])
    }
}
