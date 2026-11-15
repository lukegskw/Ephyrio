import SwiftUI

/// The launch animation, drawn over the whole app on a cold start: the app loads underneath while it plays, nothing waits
/// for it, a tap skips it, and it is never shown again when the app returns from the background.
struct LaunchAnimationView: View {
    let finished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var clock = LaunchClock()
    @State private var isFinished = false

    private var reduceMotion: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--force-reduce-motion") { return true }
        #endif
        return systemReduceMotion
    }

    /// DEBUG only: `--freeze-launch-animation 0.6` holds the animation at that moment (it never ends), to look at one frame.
    private var frozenTime: Double? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--freeze-launch-animation"), arguments.indices.contains(index + 1) {
            return Double(arguments[index + 1])
        }
        #endif
        return nil
    }

    var body: some View {
        let duration = LaunchChoreography.duration(reduceMotion: reduceMotion)
        TimelineView(.animation(paused: isFinished)) { context in
            let time = frozenTime ?? clock.advance(to: context.date)
            #if DEBUG
            let _ = StartupTrace.frame()
            #endif
            let pose = LaunchChoreography.pose(at: time, reduceMotion: reduceMotion)
            let beats = reduceMotion ? 0 : LaunchChoreography.beatsPassed(at: time)
            ZStack {
                Theme.ink
                JellyfishMark(pose: pose)
                if !reduceMotion { notes(pose) }
            }
            .ignoresSafeArea()
            .opacity(pose.opacity)
            .modifier(BeatHaptics(beats: beats))
            .onChange(of: frozenTime == nil && time >= duration) { _, over in if over { finish() } }
        }
        .contentShape(Rectangle())
        #if DEBUG
        .onAppear { StartupTrace.log("launch animation appears (first frame being drawn)") }
        #endif
        .onTapGesture { if frozenTime == nil { finish() } }
        .task {
            // The animation ends when its own time is up (see `LaunchClock`); this only guards against frames that never
            // come, so the overlay cannot stay on top of the app for ever.
            guard frozenTime == nil else { return }
            try? await Task.sleep(for: .seconds(duration * 3 + 2))
            finish()
        }
        // One element for assistive technology: the app name, so nothing reads the drawing piece by piece.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ephyrio")
        .accessibilityValue(reduceMotion ? L10n.text("static") : L10n.text("animated"))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("launchAnimation")
    }

    /// One small note per beat rising from the earcup on its side.
    private func notes(_ pose: LaunchPose) -> some View {
        let scale = LaunchLayout.scale
        return ZStack {
            ForEach(Array(pose.notes.enumerated()), id: \.offset) { _, note in
                Image(systemName: "music.note")
                    .font(.system(size: 32 * LaunchLayout.markWidth / 168, weight: .bold))
                    .foregroundStyle(Color(red: 0.914, green: 0.769, blue: 0.416))
                    .opacity(sin(Double.pi * note.progress))
                    .scaleEffect(0.8 + 0.4 * note.progress)
                    // From above the earcup, drifting outwards and up. Design units are 1/scale points.
                    .offset(x: (note.side * (310 + 70 * note.progress)) * scale,
                            y: (-70 - 150 * note.progress - pose.lift) * scale)
            }
        }
    }

    private func finish() {
        guard !isFinished else { return }
        #if DEBUG
        StartupTrace.log("launch animation finished")
        #endif
        isFinished = true
        finished()
    }
}

/// A light tap on each beat, on the phone (the other platforms have no haptics). Follows the system's haptics setting.
private struct BeatHaptics: ViewModifier {
    let beats: Int

    func body(content: Content) -> some View {
        #if os(iOS)
        content.sensoryFeedback(trigger: beats) { _, new in
            new == 0 ? nil : (new >= LaunchChoreography.beatTimes.count ? .impact(weight: .medium) : .impact(weight: .light))
        }
        #else
        content
        #endif
    }
}

/// Once per process: a return from the background builds no new view that could play it again.
@MainActor
enum LaunchAnimation {
    private(set) static var hasPlayed = false
    static func markPlayed() { hasPlayed = true }
}

extension View {
    /// Plays the launch animation over this view on the first appearance in this process.
    func launchAnimation(enabled: Bool = true) -> some View {
        modifier(LaunchAnimationModifier(enabled: enabled))
    }
}

private struct LaunchAnimationModifier: ViewModifier {
    let enabled: Bool
    @State private var playing = !LaunchAnimation.hasPlayed

    func body(content: Content) -> some View {
        content.overlay {
            if enabled && playing {
                LaunchAnimationView {
                    LaunchAnimation.markPlayed()
                    playing = false
                }
                .transition(.identity)
            }
        }
    }
}
