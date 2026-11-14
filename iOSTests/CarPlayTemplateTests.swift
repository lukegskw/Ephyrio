import CarPlay
import Testing
import UIKit
@testable import JellyBeat

@MainActor @Suite struct CarPlayTemplateTests {
    @Test func theRootUsesTheSystemLimitAndEachTabHasItsOwnNamedRootAndIcon() throws {
        let bar = try #require(CarPlayTemplates.root() as? CPTabBarTemplate)
        let expected = Array(["Home", "Library", "Playlists", "Search"].prefix(CPTabBarTemplate.maximumTabCount))
        #expect(bar.templates.count <= CPTabBarTemplate.maximumTabCount)
        #expect(bar.templates.map(\.tabTitle) == expected.map(Optional.some))
        let lists = try bar.templates.map { try #require($0 as? CPListTemplate) }
        #expect(lists.map(\.title) == expected.map(Optional.some))
        #expect(lists.allSatisfy { $0.tabImage != nil })
        #expect(Set(lists.map(ObjectIdentifier.init)).count == expected.count, "tabs must not reuse the same root")
    }

    @Test func aLowerLimitCannotConstructTooManyTabs() throws {
        let limit = min(2, CPTabBarTemplate.maximumTabCount)
        let bar = try #require(CarPlayTemplates.root(maximumTabCount: limit) as? CPTabBarTemplate)
        #expect(bar.templates.count == limit)
        #expect(bar.templates.first?.tabTitle == "Home")
    }

    @Test func noTabCapacityStillProducesAValidListRoot() throws {
        for limit in [-1, 0] {
            let list = try #require(CarPlayTemplates.root(maximumTabCount: limit) as? CPListTemplate)
            #expect(list.title == "JellyBeat")
        }
    }
}

@MainActor @Suite struct CarPlaySymbolTests {
    private func whiteBounds(_ image: UIImage) throws -> CGRect {
        let cg = try #require(image.cgImage)
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var left = width, right = -1, top = height, bottom = -1
        for y in 0..<height { for x in 0..<width {
            let p = (y * width + x) * 4
            if pixels[p] > 220 && pixels[p + 1] > 220 && pixels[p + 2] > 220 && pixels[p + 3] > 220 {
                left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
            }
        } }
        try #require(right >= left && bottom >= top, "The rendered symbol must contain visible white pixels")
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

    @Test(arguments: ["textformat.abc", "list.bullet", "arrow.up"])
    func placeholdersPreserveTheSourceGlyphProportions(symbol: String) throws {
        let source = try #require(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 48)))
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        let raster = UIGraphicsImageRenderer(size: source.size).image { _ in source.draw(at: .zero) }
        let original = try whiteBounds(raster)
        let displayed = try whiteBounds(CarPlayArtwork.placeholder(symbol: symbol))
        #expect(abs(displayed.width / displayed.height - original.width / original.height) < 0.15,
                "Wide glyphs must fit inside the square without being squeezed")
    }
}
