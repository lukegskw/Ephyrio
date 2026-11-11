import CoreGraphics
import SwiftUI

/// The colour a cover is mostly "about", used as a faint wash behind album, artist and playlist headers.
enum DominantColor {
    struct RGB: Equatable, Sendable {
        var red: Double
        var green: Double
        var blue: Double
    }

    /// A weighted average over a 16 by 16 thumbnail. Saturated, mid-light pixels count the most, so a coloured subject
    /// wins over a grey, black or white background (a plain average of most covers is a muddy brown).
    /// Nil for an image with nothing visible in it.
    static func average(of image: CGImage) -> RGB? {
        let size = 16
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: size * size * 4)

        var red = 0.0, green = 0.0, blue = 0.0, total = 0.0
        for index in 0..<(size * size) {
            let alpha = Double(pixels[index * 4 + 3]) / 255
            guard alpha > 0.05 else { continue }
            // The context stores premultiplied colour; undo that so a half-transparent pixel keeps its true colour.
            let r = min(Double(pixels[index * 4]) / 255 / alpha, 1)
            let g = min(Double(pixels[index * 4 + 1]) / 255 / alpha, 1)
            let b = min(Double(pixels[index * 4 + 2]) / 255 / alpha, 1)
            let high = max(r, g, b), low = min(r, g, b)
            let lightness = (high + low) / 2
            let balance = 1 - abs(2 * lightness - 1)                      // 0 at pure black or white, 1 at mid-light
            let saturation = balance > 0.0001 ? min((high - low) / balance, 1) : 0
            let weight = (0.02 + saturation * balance) * alpha
            red += r * weight; green += g * weight; blue += b * weight
            total += weight
        }
        guard total > 0 else { return nil }
        return RGB(red: red / total, green: green / total, blue: blue / total)
    }

    /// The tint for a header wash: the same hue with its brightest channel capped, so white text stays readable and the
    /// screen stays graphite (ADR-001: colour is an accent, never a bright surface).
    static func wash(_ rgb: RGB) -> RGB {
        let peak = max(rgb.red, rgb.green, rgb.blue)
        let scale = peak > 0.5 ? 0.5 / peak : 1
        return RGB(red: rgb.red * scale, green: rgb.green * scale, blue: rgb.blue * scale)
    }
}

extension DominantColor.RGB {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
}
