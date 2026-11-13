// Renders the launch screen pictures from the same drawing the launch animation uses, so the first frame of the
// animation is exactly what the system showed. Run from the repository root:
//
//   swiftc scripts/render-launch-image.swift Shared/Launch/JellyfishMark.swift -o /tmp/render-launch-image \
//     && /tmp/render-launch-image
//
// It writes the PNGs into iOS/Assets.xcassets/LaunchMark.imageset and tvOS/Assets.xcassets/LaunchMark.imageset.
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

@MainActor
func render(width: CGFloat, scale: CGFloat, to path: String) {
    // `LaunchLayout.markWidth` is per platform; this script renders both sizes by scaling the picture.
    let natural = LaunchLayout.canvasSize
    let factor = width / LaunchLayout.markWidth
    let renderer = ImageRenderer(content: JellyfishMark(pose: .rest).scaleEffect(factor).frame(width: natural.width * factor, height: natural.height * factor))
    renderer.scale = scale
    guard let image = renderer.cgImage,
          let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { print("could not render \(path)"); exit(1) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { print("could not write \(path)"); exit(1) }
    print("wrote \(path) (\(image.width) x \(image.height) px)")
}

@main
struct RenderLaunchImage {
    @MainActor static func main() {
        // iPhone and iPad: the mark is 168 pt wide, at 1x, 2x and 3x.
        for scale in [1, 2, 3] as [CGFloat] {
            render(width: 168, scale: scale, to: "iOS/Assets.xcassets/LaunchMark.imageset/launch-mark\(scale == 1 ? "" : "@\(Int(scale))x").png")
        }
        // Apple TV: the mark is 300 pt wide on a 1920 x 1080 point screen, at 1x and 2x.
        for scale in [1, 2] as [CGFloat] {
            render(width: 300, scale: scale, to: "tvOS/Assets.xcassets/LaunchMark.imageset/launch-mark\(scale == 1 ? "" : "@\(Int(scale))x").png")
        }
    }
}
