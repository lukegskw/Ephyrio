import CoreGraphics
import Testing
import JellyCore
@testable import JellyBeat

/// Builds a 32 by 32 image whose left half is `left` and right half is `right` (components 0 to 1, with alpha).
private func image(left: (Double, Double, Double, Double), right: (Double, Double, Double, Double)? = nil) -> CGImage {
    let size = 32
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func fill(_ c: (Double, Double, Double, Double), _ rect: CGRect) {
        context.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3))
        context.fill(rect)
    }
    fill(left, CGRect(x: 0, y: 0, width: right == nil ? size : size / 2, height: size))
    if let right { fill(right, CGRect(x: size / 2, y: 0, width: size / 2, height: size)) }
    return context.makeImage()!
}

@Test func aSolidCoverGivesItsOwnColour() throws {
    let color = try #require(DominantColor.average(of: image(left: (0.9, 0.1, 0.1, 1))))
    #expect(abs(color.red - 0.9) < 0.05)
    #expect(abs(color.green - 0.1) < 0.05)
    #expect(abs(color.blue - 0.1) < 0.05)
}

@Test func aColouredSubjectBeatsAGreyBackground() throws {
    // Half vivid blue (0.1, 0.2, 0.9), half mid grey. A plain average is (0.3, 0.35, 0.7), a dull blue-grey; weighting
    // by saturation must give almost the pure blue, so these limits only the weighted version can meet.
    let color = try #require(DominantColor.average(of: image(left: (0.1, 0.2, 0.9, 1), right: (0.5, 0.5, 0.5, 1))))
    #expect(color.blue > 0.85, "blue should dominate, got \(color)")
    #expect(color.red < 0.2, "the grey must barely tint it, got \(color)")
}

@Test func blackAndWhiteBackgroundsDoNotWashOutTheSubject() throws {
    let onBlack = try #require(DominantColor.average(of: image(left: (0.1, 0.8, 0.3, 1), right: (0, 0, 0, 1))))
    let onWhite = try #require(DominantColor.average(of: image(left: (0.1, 0.8, 0.3, 1), right: (1, 1, 1, 1))))
    // The subject is (0.1, 0.8, 0.3). A plain average with black or white would pull green far down or red far up.
    #expect(onBlack.green > 0.7 && onBlack.green - onBlack.red > 0.6, "got \(onBlack)")
    #expect(onWhite.green - onWhite.red > 0.6, "got \(onWhite)")
}

@Test func aGreyCoverStaysGrey() throws {
    let color = try #require(DominantColor.average(of: image(left: (0.4, 0.4, 0.4, 1))))
    #expect(abs(color.red - color.green) < 0.02 && abs(color.green - color.blue) < 0.02)
    #expect(abs(color.red - 0.4) < 0.05)
}

@Test func aFullyTransparentImageHasNoColour() {
    #expect(DominantColor.average(of: image(left: (1, 0, 0, 0))) == nil)
}

@Test func halfTransparentPixelsKeepTheirTrueColour() throws {
    // Premultiplied storage would make a 50% red look dark red: the colour must still come out as red.
    let color = try #require(DominantColor.average(of: image(left: (1, 0, 0, 0.5))))
    #expect(color.red > 0.9 && color.green < 0.1)
}

@Test func theWashKeepsTheHueButCapsTheBrightness() {
    let bright = DominantColor.wash(.init(red: 1, green: 0.5, blue: 0))
    #expect(abs(bright.red - 0.5) < 0.001)
    #expect(abs(bright.green - 0.25) < 0.001)
    #expect(bright.blue == 0)
    let dark = DominantColor.wash(.init(red: 0.2, green: 0.3, blue: 0.1))
    #expect(dark == .init(red: 0.2, green: 0.3, blue: 0.1), "a colour that is already dark is left alone")
}

@MainActor
@Test func theArtworkStoreComputesAWashOncePerCover() async throws {
    let store = ComponentPreviewData.artwork
    let cover = ImageRef(itemID: "ember-hours")
    let first = try #require(await store.washColor(for: cover, width: 300))
    let second = try #require(await store.washColor(for: cover, width: 300))
    #expect(first == second)
    #expect(max(first.red, first.green, first.blue) <= 0.5001, "the wash is never brighter than half")
}
