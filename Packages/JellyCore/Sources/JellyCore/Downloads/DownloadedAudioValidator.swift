import Foundation
import AVFoundation

public enum DownloadedAudioValidator {
    /// Reject manifests and non-finite assets: a local playlist may still depend on remote media segments.
    public static func isPlayable(_ url: URL) async -> Bool {
        guard url.isFileURL, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let prefix = try? handle.read(upToCount: 256), !prefix.isEmpty else { return false }
        let text = String(decoding: prefix, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.hasPrefix("#EXTM3U"), !text.hasPrefix("<"), !text.hasPrefix("{") else { return false }
        do {
            let asset = AVURLAsset(url: url)
            let (playable, duration) = try await asset.load(.isPlayable, .duration)
            return playable && duration.isNumeric && duration.seconds.isFinite && duration.seconds > 0
        } catch { return false }
    }
}
