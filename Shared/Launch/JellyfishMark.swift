import SwiftUI

/// Where and how big the character is on the launch screen and in the launch animation. The launch screen image is
/// rendered from `JellyfishMark` with these numbers (`scripts/render-launch-image.swift`), so the first frame of the
/// animation is the picture the system already showed.
enum LaunchLayout {
    /// The mark is 684 by 610 design units; the picture around it leaves room for the glow.
    static let markUnits = CGSize(width: 684, height: 610)
    static let paddingUnits: CGFloat = 60
    static var canvasUnits: CGSize {
        CGSize(width: markUnits.width + 2 * paddingUnits, height: markUnits.height + 2 * paddingUnits)
    }
    /// Width of the character in points.
    static var markWidth: CGFloat {
        #if os(tvOS)
        300
        #else
        168
        #endif
    }
    static var scale: CGFloat { markWidth / markUnits.width }
    /// Size in points of the whole picture (the mark and its padding).
    static var canvasSize: CGSize { CGSize(width: canvasUnits.width * scale, height: canvasUnits.height * scale) }
}

/// What the character is doing at one moment of the launch animation. All zero is the picture on the launch screen.
struct LaunchPose: Equatable {
    struct Note: Equatable {
        /// -1 rises from the left earcup, 1 from the right one.
        var side: Double
        /// 0 as it appears, 1 as it is gone.
        var progress: Double
    }

    /// Extra size of the bell (0.1 is 10 % bigger); the headphones follow at half of it.
    var bell = 0.0
    /// How much the tentacles sway, 0 straight to 1 fully.
    var wave = 0.0
    var phase = 0.0
    /// 0 at rest to 1 on the beat: the headphones and the bell glow.
    var glow = 0.0
    /// Rise in design units.
    var lift = 0.0
    var notes: [Note] = []
    /// Of the whole overlay, so the app shows through at the end.
    var opacity = 1.0

    static let rest = LaunchPose()
}

/// The happy jellyfish with headphones (ADR-014), drawn in code so it can move. Colours are the logo's own.
struct JellyfishMark: View {
    var pose: LaunchPose = .rest

    var body: some View {
        Canvas { context, size in
            let scale = size.width / LaunchLayout.canvasUnits.width
            context.scaleBy(x: scale, y: scale)
            // Design units: the mark starts at (170, 130); the padding is around it.
            context.translateBy(x: LaunchLayout.paddingUnits - 170, y: LaunchLayout.paddingUnits - 130 - pose.lift)
            Self.draw(pose, in: &context)
        }
        .frame(width: LaunchLayout.canvasSize.width, height: LaunchLayout.canvasSize.height)
        .accessibilityHidden(true)
    }

    // MARK: Colours (the logo's)

    private static func color(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
              blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
    private static let gold = color(0xe9c46a)
    private static let faceInk = color(0x0a3d23)
    private static let cup = color(0x1c211e)

    // MARK: Shapes (design units)

    private static var bellPath: Path {
        var path = Path()
        path.move(to: CGPoint(x: 252, y: 520))
        path.addCurve(to: CGPoint(x: 512, y: 205), control1: CGPoint(x: 252, y: 320), control2: CGPoint(x: 372, y: 205))
        path.addCurve(to: CGPoint(x: 772, y: 520), control1: CGPoint(x: 652, y: 205), control2: CGPoint(x: 772, y: 320))
        // The scalloped edge, right to left.
        for (control, end) in [((740.0, 578.0), (700.0, 542.0)), ((660.0, 594.0), (620.0, 548.0)), ((580.0, 598.0), (540.0, 550.0)),
                               ((512.0, 584.0), (484.0, 550.0)), ((444.0, 598.0), (404.0, 548.0)), ((364.0, 594.0), (324.0, 542.0)),
                               ((284.0, 578.0), (252.0, 520.0))] {
            path.addQuadCurve(to: CGPoint(x: end.0, y: end.1), control: CGPoint(x: control.0, y: control.1))
        }
        path.closeSubpath()
        return path
    }

    private static var bandPath: Path {
        var path = Path()
        path.move(to: CGPoint(x: 230, y: 480))
        path.addCurve(to: CGPoint(x: 794, y: 480), control1: CGPoint(x: 205, y: 62), control2: CGPoint(x: 819, y: 62))
        return path
    }

    /// The four tentacles, 42 % of their first length (ADR-014). `wave` bends them; 0 leaves them still.
    private static func tentacle(_ index: Int, wave: Double, phase: Double) -> Path {
        // start, then (control 1, control 2, end) per segment, as first drawn at full length.
        let shapes: [[(Double, Double)]] = [
            [(392, 565), (348, 650), (436, 710), (392, 790), (372, 828), (394, 850), (384, 880)],
            [(472, 575), (436, 660), (508, 720), (472, 800), (456, 836), (476, 858), (468, 905)],
            [(552, 575), (588, 660), (516, 720), (552, 800), (568, 836), (548, 858), (556, 905)],
            [(632, 565), (676, 650), (588, 710), (632, 790), (652, 828), (630, 850), (640, 880)],
        ]
        func point(_ p: (Double, Double)) -> CGPoint {
            let y = 565 + (p.1 - 565) * 0.42
            let reach = (y - 565) / 143                     // 0 at the bell, 1 at the tip
            let x = p.0 + wave * 15 * sin(phase + y / 28 + Double(index) * 0.9) * reach
            return CGPoint(x: x, y: y)
        }
        let points = shapes[index].map(point)
        var path = Path()
        path.move(to: points[0])
        path.addCurve(to: points[3], control1: points[1], control2: points[2])
        path.addCurve(to: points[6], control1: points[4], control2: points[5])
        return path
    }

    private static func draw(_ pose: LaunchPose, in context: inout GraphicsContext) {
        let pivot = CGPoint(x: 512, y: 540)
        func scaled(_ factor: Double) -> CGAffineTransform {
            CGAffineTransform(translationX: pivot.x, y: pivot.y).scaledBy(x: factor, y: factor).translatedBy(x: -pivot.x, y: -pivot.y)
        }
        let bellTransform = scaled(1 + pose.bell)
        let phonesTransform = scaled(1 + pose.bell / 2)

        // Tentacles first, so the bell covers where they start.
        let tentacleShading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [color(0x2bb673), color(0x2bb673, 0.35)]), startPoint: CGPoint(x: 0, y: 565), endPoint: CGPoint(x: 0, y: 725))
        for index in 0..<4 {
            context.stroke(tentacle(index, wave: pose.wave, phase: pose.phase), with: tentacleShading,
                           style: StrokeStyle(lineWidth: 34, lineCap: .round))
        }

        // The glow behind the bell: always a little, more on the beat.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 26))
            layer.fill(bellPath.applying(bellTransform), with: .color(color(0x2bb673, 0.30 + 0.35 * pose.glow)))
        }

        let bell = bellPath.applying(bellTransform)
        context.fill(bell, with: .linearGradient(Gradient(colors: [color(0x4fe09a), color(0x0f7a45)]),
                                                  startPoint: CGPoint(x: 512, y: 205), endPoint: CGPoint(x: 512, y: 598)))

        var highlight = Path()
        highlight.move(to: CGPoint(x: 338, y: 400))
        highlight.addCurve(to: CGPoint(x: 480, y: 276), control1: CGPoint(x: 362, y: 330), control2: CGPoint(x: 420, y: 290))
        context.stroke(highlight.applying(bellTransform), with: .color(.white.opacity(0.4)),
                       style: StrokeStyle(lineWidth: 22, lineCap: .round))

        // The face.
        var face = Path()
        face.move(to: CGPoint(x: 392, y: 430)); face.addQuadCurve(to: CGPoint(x: 452, y: 430), control: CGPoint(x: 422, y: 392))
        face.move(to: CGPoint(x: 572, y: 430)); face.addQuadCurve(to: CGPoint(x: 632, y: 430), control: CGPoint(x: 602, y: 392))
        face.move(to: CGPoint(x: 446, y: 478)); face.addQuadCurve(to: CGPoint(x: 578, y: 478), control: CGPoint(x: 512, y: 548))
        context.stroke(face.applying(bellTransform), with: .color(faceInk), style: StrokeStyle(lineWidth: 20, lineCap: .round))
        for x in [372.0, 652.0] {
            let cheek = Path(ellipseIn: CGRect(x: x - 28, y: 486 - 28, width: 56, height: 56)).applying(bellTransform)
            context.fill(cheek, with: .color(gold.opacity(0.5)))
        }

        // Headphones: they glow gold on the beat.
        let band = bandPath.applying(phonesTransform)
        let cups = [CGRect(x: 190, y: 425, width: 86, height: 150), CGRect(x: 748, y: 425, width: 86, height: 150)]
            .map { Path(roundedRect: $0, cornerRadius: 40).applying(phonesTransform) }
        if pose.glow > 0 {
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 18))
                layer.stroke(band, with: .color(gold.opacity(0.9 * pose.glow)), style: StrokeStyle(lineWidth: 40, lineCap: .round))
                for path in cups { layer.stroke(path, with: .color(gold.opacity(0.9 * pose.glow)), style: StrokeStyle(lineWidth: 30)) }
            }
        }
        context.stroke(band, with: .color(gold), style: StrokeStyle(lineWidth: 30, lineCap: .round))
        for path in cups {
            context.fill(path, with: .color(cup))
            context.stroke(path, with: .color(gold), style: StrokeStyle(lineWidth: 16))
        }
    }
}

#if DEBUG
#Preview("Jellyfish") {
    JellyfishMark(pose: LaunchPose(bell: 0.1, wave: 1, phase: 1, glow: 1))
        .padding()
        .background(Color(red: 0.05, green: 0.06, blue: 0.055))
}
#endif
