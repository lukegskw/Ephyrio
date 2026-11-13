import SwiftUI
import Testing
import UIKit
@testable import JellyBeat

@Suite struct LaunchChoreographyTests {
    @Test func theFirstFrameIsExactlyTheLaunchScreenPicture() {
        #expect(LaunchChoreography.pose(at: 0, reduceMotion: false) == .rest, "any difference would show as a jump")
        #expect(LaunchChoreography.pose(at: 0, reduceMotion: true) == .rest)
        #expect(LaunchChoreography.pose(at: -1, reduceMotion: false) == .rest, "a clock a little behind must not move it either")
    }

    @Test func itStaysWithinTheTimeBudget() {
        #expect(LaunchChoreography.duration(reduceMotion: false) <= 1.5)
        #expect(LaunchChoreography.duration(reduceMotion: true) <= 0.8)
    }

    @Test func theAppIsHiddenUntilTheThirdBeatAndFullyVisibleAtTheEnd() {
        let end = LaunchChoreography.duration(reduceMotion: false)
        #expect(LaunchChoreography.pose(at: end, reduceMotion: false).opacity == 0)
        for step in 0...100 {
            let time = LaunchChoreography.beatTimes[2] * Double(step) / 100
            #expect(LaunchChoreography.pose(at: time, reduceMotion: false).opacity == 1, "at \(time) s the app must not show yet")
        }
    }

    @Test func theOverlayNeverBecomesMoreOpaqueAgain() {
        for reduce in [false, true] {
            var last = 1.0
            let end = LaunchChoreography.duration(reduceMotion: reduce)
            for step in 0...200 {
                let opacity = LaunchChoreography.pose(at: end * Double(step) / 200, reduceMotion: reduce).opacity
                #expect(opacity <= last + 1e-9, "opacity went up at step \(step) (reduce motion \(reduce))")
                last = opacity
            }
        }
    }

    @Test func reduceMotionMovesNothing() {
        for step in 0...60 {
            let pose = LaunchChoreography.pose(at: 0.6 * Double(step) / 60, reduceMotion: true)
            #expect(pose.bell == 0 && pose.wave == 0 && pose.glow == 0 && pose.lift == 0 && pose.notes.isEmpty)
        }
        #expect(LaunchChoreography.pose(at: 0.1, reduceMotion: true).opacity == 1, "the picture stays first")
    }

    @Test func theBellPulsesOnEachBeatAndRestsBetween() {
        for beat in LaunchChoreography.beatTimes {
            let middle = LaunchChoreography.pose(at: beat + LaunchChoreography.pulseLength / 2, reduceMotion: false)
            #expect(middle.bell > 0.05, "no pulse at the beat \(beat)")
            #expect(middle.glow > 0.9)
        }
        let between = LaunchChoreography.pose(at: 0.54, reduceMotion: false)       // after the first pulse, before the second
        #expect(between.bell == 0 && between.glow == 0)
        #expect(LaunchChoreography.pose(at: 0.05, reduceMotion: false).bell == 0, "nothing before the first beat")
    }

    @Test func hapticTapsFollowTheBeatsAndAreFew() {
        let beats = LaunchChoreography.beatTimes
        #expect(beats.count <= 3, "a haptic burst would be annoying")
        #expect(beats.allSatisfy { $0 < LaunchChoreography.duration(reduceMotion: false) })
        #expect(LaunchChoreography.beatsPassed(at: beats[0] - 0.001) == 0)
        #expect(LaunchChoreography.beatsPassed(at: beats[0]) == 1)
        #expect(LaunchChoreography.beatsPassed(at: beats[1]) == 2)
        #expect(LaunchChoreography.beatsPassed(at: beats[2]) == 3)
        #expect(LaunchChoreography.beatsPassed(at: 10) == 3)
    }

    @Test func notesRiseOnlyAfterTheirBeat() {
        #expect(LaunchChoreography.pose(at: 0.1, reduceMotion: false).notes.isEmpty)
        let soon = LaunchChoreography.pose(at: 0.35, reduceMotion: false).notes
        #expect(soon.count == 1 && soon[0].side == -1 && soon[0].progress > 0 && soon[0].progress < 1)
        let later = LaunchChoreography.pose(at: 0.75, reduceMotion: false).notes
        #expect(Set(later.map(\.side)) == [-1, 1], "the first note is still rising and the second comes from the other side")
    }
}

/// The launch screen picture is a file in the asset catalog; the animation draws the same thing live. They only match
/// if the file is rendered again whenever the drawing changes (`scripts/render-launch-image.swift`).
@MainActor @Suite struct LaunchPictureTests {
    private func pixels(of image: CGImage, width: Int, height: Int) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        data.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return data
    }

    @Test func theLaunchScreenPictureMatchesTheFirstFrameOfTheAnimation() throws {
        let asset = try #require(UIImage(named: "LaunchMark")?.cgImage, "the LaunchMark image is not in the app")
        let renderer = ImageRenderer(content: JellyfishMark(pose: .rest))
        renderer.scale = 3
        let live = try #require(renderer.uiImage?.cgImage)
        // The same size, give or take the rounding of a fractional picture.
        #expect(abs(live.width - asset.width) <= 2 && abs(live.height - asset.height) <= 2,
                "live \(live.width)x\(live.height) px, file \(asset.width)x\(asset.height) px")

        let a = pixels(of: asset, width: asset.width, height: asset.height)
        let b = pixels(of: live, width: asset.width, height: asset.height)
        var total = 0
        var far = 0
        for index in 0..<a.count {
            let difference = abs(Int(a[index]) - Int(b[index]))
            total += difference
            if difference > 48 { far += 1 }
        }
        let mean = Double(total) / Double(a.count)
        let farShare = Double(far) / Double(a.count)
        #expect(mean < 3, "the pictures differ (mean difference \(mean) of 255): render the launch image again")
        #expect(farShare < 0.01, "\(farShare * 100) % of the values are far apart")
    }

    @Test func theLaunchScreenIsDeclaredWithThePictureAndTheGraphite() {
        let info = Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any]
        #expect(info?["UIImageName"] as? String == "LaunchMark")
        #expect(info?["UIColorName"] as? String == "LaunchBackground")
        #expect(UIColor(named: "LaunchBackground") != nil, "the background colour is missing from the asset catalog")
    }
}
