#if DEBUG
import SwiftUI
import AppKit
import JellyCore

/// A separate local graph: never authenticates, opens streams or sends playback reports.
@MainActor private final class MacPreviewData {
    let player: PlayerEngine
    init() {
        player = PlayerEngine(backend: MacSilentBackend()) { URL(string: "https://audio.invalid/\($0.id)") }
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("--empty-queue") {
            player.play(ComponentPreviewData.tracks, startingAt: args.contains("--long-title") ? 2 : 0)
            player.pause()
        }
    }
}

@MainActor private final class MacSilentBackend: PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var volume: Float = 1
    func load(current: URL, next: URL?, autoplay: Bool) {}
    func setNext(_ url: URL?) {}
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async {}
    func stop() {}
}

struct MacShellPreview: View {
    @State private var data = MacPreviewData()
    var body: some View {
        MacAppShell(player: data.player)
            .environment(\.artworkStore, ComponentPreviewData.artwork)
            .jellyBeatTheme()
            .background(MacPreviewWindowProbe().frame(width: 0, height: 0))
    }
}

/// A minimum-size fixture survives macOS window restoration; optional diagnostics contain geometry only.
private struct MacPreviewWindowProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> ProbeView { ProbeView() }
    func updateNSView(_ view: ProbeView, context: Context) {}
    final class ProbeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            Task { @MainActor [weak self] in
                guard let window = self?.window else { return }
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--minimum-window") {
                    var frame = window.frame
                    frame.size = window.minSize
                    window.setFrame(frame, display: true)
                }
                if arguments.contains("--window-diagnostics") {
                    StartupTrace.log("Mac fixture window frame \(window.frame), minimum \(window.minSize)")
                }
            }
        }
    }
}

#Preview("Mac shell") { MacShellPreview().frame(width: 1100, height: 720) }
#endif
