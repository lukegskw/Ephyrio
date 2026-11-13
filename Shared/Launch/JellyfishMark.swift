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

/// The happy jellyfish with headphones (ADR-014), drawn with plain SwiftUI shapes so it can move. It is not a `Canvas`:
/// the first use of a `Canvas` after an installation stalled the main thread for a third of a second or more in the
/// simulator (any drawing at all, even one flat ellipse; found by timing the frames of a fresh install, see ADR-015), which froze the launch picture before
/// the animation began. Plain shapes with gradients, strokes and blur do not. Colours are the logo's own.
struct JellyfishMark: View {
    var pose: LaunchPose = .rest

    /// Every shape is laid out in a 1024 by 1024 design space (the logo's), so the paths below use the logo's numbers.
    private static let space: CGFloat = 1024
    private static let pivot = UnitPoint(x: 512 / 1024, y: 540 / 1024)

    var body: some View {
        ZStack {
            tentacles
            Group {
                BellShape().fill(Self.color(0x2bb673, 0.30 + 0.35 * pose.glow)).blur(radius: 26)
                BellShape().fill(LinearGradient(colors: [Self.color(0x4fe09a), Self.color(0x0f7a45)],
                                                startPoint: Self.unit(y: 205), endPoint: Self.unit(y: 598)))
                HighlightShape().stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 22, lineCap: .round))
                FaceShape().stroke(Self.faceInk, style: StrokeStyle(lineWidth: 20, lineCap: .round))
                CheeksShape().fill(Self.gold.opacity(0.5))
            }
            .scaleEffect(1 + pose.bell, anchor: Self.pivot)
            headphones.scaleEffect(1 + pose.bell / 2, anchor: Self.pivot)
        }
        .frame(width: Self.space, height: Self.space)
        // Design units -> the picture: the mark starts at (170, 130) and the padding surrounds it.
        .offset(x: LaunchLayout.paddingUnits - 170, y: LaunchLayout.paddingUnits - 130 - pose.lift)
        .frame(width: LaunchLayout.canvasUnits.width, height: LaunchLayout.canvasUnits.height, alignment: .topLeading)
        .scaleEffect(LaunchLayout.scale, anchor: .topLeading)
        .frame(width: LaunchLayout.canvasSize.width, height: LaunchLayout.canvasSize.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private var tentacles: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { index in
                TentacleShape(index: index, wave: pose.wave, phase: pose.phase)
                    .stroke(LinearGradient(colors: [Self.color(0x2bb673), Self.color(0x2bb673, 0.35)],
                                           startPoint: Self.unit(y: 565), endPoint: Self.unit(y: 725)),
                            style: StrokeStyle(lineWidth: 34, lineCap: .round))
            }
        }
    }

    /// The headphones glow gold on the beat.
    private var headphones: some View {
        ZStack {
            if pose.glow > 0 {
                BandShape().stroke(Self.gold.opacity(0.9 * pose.glow), style: StrokeStyle(lineWidth: 40, lineCap: .round)).blur(radius: 18)
                CupsShape().stroke(Self.gold.opacity(0.9 * pose.glow), lineWidth: 30).blur(radius: 18)
            }
            BandShape().stroke(Self.gold, style: StrokeStyle(lineWidth: 30, lineCap: .round))
            CupsShape().fill(Self.cup)
            CupsShape().stroke(Self.gold, lineWidth: 16)
        }
    }

    private static func unit(y: CGFloat) -> UnitPoint { UnitPoint(x: 0.5, y: y / space) }

    private static func color(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
              blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
    private static let gold = color(0xe9c46a)
    private static let faceInk = color(0x0a3d23)
    private static let cup = color(0x1c211e)
}

// MARK: Shapes (the logo's design units; the rectangle they are given is not used)

private struct BellShape: Shape {
    func path(in rect: CGRect) -> Path {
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
}

private struct HighlightShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 338, y: 400))
        path.addCurve(to: CGPoint(x: 480, y: 276), control1: CGPoint(x: 362, y: 330), control2: CGPoint(x: 420, y: 290))
        return path
    }
}

private struct FaceShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 392, y: 430)); path.addQuadCurve(to: CGPoint(x: 452, y: 430), control: CGPoint(x: 422, y: 392))
        path.move(to: CGPoint(x: 572, y: 430)); path.addQuadCurve(to: CGPoint(x: 632, y: 430), control: CGPoint(x: 602, y: 392))
        path.move(to: CGPoint(x: 446, y: 478)); path.addQuadCurve(to: CGPoint(x: 578, y: 478), control: CGPoint(x: 512, y: 548))
        return path
    }
}

private struct CheeksShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in [372.0, 652.0] { path.addEllipse(in: CGRect(x: x - 28, y: 486 - 28, width: 56, height: 56)) }
        return path
    }
}

private struct BandShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 230, y: 480))
        path.addCurve(to: CGPoint(x: 794, y: 480), control1: CGPoint(x: 205, y: 62), control2: CGPoint(x: 819, y: 62))
        return path
    }
}

private struct CupsShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in [190.0, 748.0] { path.addRoundedRect(in: CGRect(x: x, y: 425, width: 86, height: 150), cornerSize: CGSize(width: 40, height: 40)) }
        return path
    }
}

/// One of the four tentacles, 42 % of their first length (ADR-014). `wave` bends it; 0 leaves it still.
private struct TentacleShape: Shape {
    let index: Int
    let wave: Double
    let phase: Double

    // start, then (control 1, control 2, end) per segment, as first drawn at full length.
    private static let shapes: [[(Double, Double)]] = [
        [(392, 565), (348, 650), (436, 710), (392, 790), (372, 828), (394, 850), (384, 880)],
        [(472, 575), (436, 660), (508, 720), (472, 800), (456, 836), (476, 858), (468, 905)],
        [(552, 575), (588, 660), (516, 720), (552, 800), (568, 836), (548, 858), (556, 905)],
        [(632, 565), (676, 650), (588, 710), (632, 790), (652, 828), (630, 850), (640, 880)],
    ]

    func path(in rect: CGRect) -> Path {
        func point(_ p: (Double, Double)) -> CGPoint {
            let y = 565 + (p.1 - 565) * 0.42
            let reach = (y - 565) / 143                     // 0 at the bell, 1 at the tip
            let x = p.0 + wave * 15 * sin(phase + y / 28 + Double(index) * 0.9) * reach
            return CGPoint(x: x, y: y)
        }
        let points = Self.shapes[index].map(point)
        var path = Path()
        path.move(to: points[0])
        path.addCurve(to: points[3], control1: points[1], control2: points[2])
        path.addCurve(to: points[6], control1: points[4], control2: points[5])
        return path
    }
}

#if DEBUG
#Preview("Jellyfish") {
    JellyfishMark(pose: LaunchPose(bell: 0.1, wave: 1, phase: 1, glow: 1))
        .padding()
        .background(Color(red: 0.05, green: 0.06, blue: 0.055))
}
#endif
