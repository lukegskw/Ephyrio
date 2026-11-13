import Foundation

/// The launch animation "in rhythm" as a pure function of time, so what it does can be tested: the jellyfish pulses
/// three times on the beat (bell, headphones and a little music note each time), the tentacles sway, and on the third
/// beat the overlay fades away and the app shows through. Without motion (Reduce Motion) the picture just stays and
/// fades out quickly. The first frame is exactly the picture of the launch screen.
enum LaunchChoreography {
    /// Seconds. The third beat is also where the fade starts.
    static let beatTimes: [Double] = [0.20, 0.60, 1.00]
    static let pulseLength = 0.28
    private static let pulseSize: [Double] = [0.10, 0.10, 0.16]
    private static let noteLife = 0.6
    private static let fadeStart = 1.00
    private static let fadeLength = 0.40

    static func duration(reduceMotion: Bool) -> Double { reduceMotion ? 0.6 : fadeStart + fadeLength }

    /// How many beats have happened by `time` (for the haptic taps).
    static func beatsPassed(at time: Double) -> Int { beatTimes.filter { time >= $0 }.count }

    static func pose(at time: Double, reduceMotion: Bool) -> LaunchPose {
        let t = max(time, 0)
        if reduceMotion {
            var still = LaunchPose.rest
            still.opacity = t < 0.3 ? 1 : max(0, 1 - (t - 0.3) / 0.3)
            return still
        }
        var pose = LaunchPose.rest
        var peak = 0.0
        for (index, beat) in beatTimes.enumerated() {
            let into = t - beat
            if into >= 0 && into < pulseLength {
                let envelope = sin(Double.pi * into / pulseLength)          // 0 up to 1 and back to 0
                pose.bell += pulseSize[index] * envelope
                peak = max(peak, envelope)
            }
            let progress = into / noteLife
            if progress >= 0 && progress < 1 {
                pose.notes.append(.init(side: index % 2 == 0 ? -1 : 1, progress: progress))
            }
        }
        pose.glow = peak
        pose.wave = smooth(t / 0.30)
        pose.phase = t * 2 * Double.pi * 1.4
        pose.lift = 26 * (1 - pow(1 - min(t / duration(reduceMotion: false), 1), 2))      // eases out
        let fade = (t - fadeStart) / fadeLength
        pose.opacity = fade <= 0 ? 1 : max(0, 1 - smooth(fade))
        return pose
    }

    /// 0 to 1 with a soft start and end.
    private static func smooth(_ x: Double) -> Double {
        let clamped = min(max(x, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}
