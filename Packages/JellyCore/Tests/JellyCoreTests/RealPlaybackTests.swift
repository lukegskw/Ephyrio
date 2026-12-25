import AVFoundation
import Foundation
import Testing
@testable import JellyCore

/// Writes a quiet sine tone as a WAV file (no server or audio assets needed).
private func writeTone(named name: String, seconds: Double, frequency: Double) throws -> URL {
    let sampleRate = 22_050
    let count = Int(Double(sampleRate) * seconds)
    var samples = Data(capacity: count * 2)
    for i in 0..<count {
        let value = Int16(0.04 * Double(Int16.max) * sin(2 * .pi * frequency * Double(i) / Double(sampleRate)))
        withUnsafeBytes(of: value.littleEndian) { samples.append(contentsOf: $0) }
    }
    func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
    func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
    var wav = Data("RIFF".utf8) + le32(36 + samples.count) + Data("WAVEfmt ".utf8) + le32(16)
    wav += le16(1) + le16(1) + le32(sampleRate) + le32(sampleRate * 2) + le16(2) + le16(16)
    wav += Data("data".utf8) + le32(samples.count) + samples

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ephyrio-\(name)-\(UUID().uuidString).wav")
    try wav.write(to: url)
    return url
}

private func track(_ id: String, duration: TimeInterval) -> Track {
    Track(id: id, title: id, artistName: "Test", artists: [], albumArtistName: nil, album: nil, trackNumber: nil,
          discNumber: nil, duration: duration, year: nil, genres: [], container: "wav", isFavorite: false,
          playCount: 0, image: nil)
}

/// Polls until `condition` holds or `timeout` passes; returns whether it held.
@MainActor
private func waitUntil(_ timeout: Double = 10, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
}

/// Integration test of the real `AVQueuePlayerBackend`: actual audio, local files, no network.
/// It plays two short, quiet tones (you may hear them for a few seconds).
@MainActor @Suite struct RealPlaybackTests {
    @Test func downloadedAudioValidationAcceptsFiniteAudioAndRejectsManifestsAndTruncation() async throws {
        let tone = try writeTone(named: "download-validation", seconds: 1, frequency: 440)
        let invalid = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
        defer { try? FileManager.default.removeItem(at: tone); try? FileManager.default.removeItem(at: invalid) }
        #expect(await DownloadedAudioValidator.isPlayable(tone))
        try Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=128000\nhttps://segments.invalid/audio.ts".utf8).write(to: invalid)
        #expect(!(await DownloadedAudioValidator.isPlayable(invalid)))
        try Data("RIFFbroken".utf8).write(to: invalid)
        #expect(!(await DownloadedAudioValidator.isPlayable(invalid)))
    }

    @Test(.timeLimit(.minutes(1)))
    func playsPausesSeeksAdvancesAndFinishes() async throws {
        let files = [
            "t1": try writeTone(named: "t1", seconds: 2.5, frequency: 440),
            "t2": try writeTone(named: "t2", seconds: 2.5, frequency: 660),
        ]
        defer { files.values.forEach { try? FileManager.default.removeItem(at: $0) } }
        let engine = PlayerEngine(backend: AVQueuePlayerBackend()) { files[$0.id] }

        // Play: time starts moving on the first track, and the real duration replaces the tagged one.
        // The very first playback can be slow to start (audio hardware warm-up, notably in the iOS simulator),
        // so the first wait is generous and its duration is printed for reference.
        let started = ContinuousClock.now
        engine.play([track("t1", duration: 99), track("t2", duration: 99)])
        #expect(engine.isPlaying)
        #expect(await waitUntil(45) { engine.elapsed > 0.4 }, "elapsed never advanced")
        print("[playback] first audio after \(ContinuousClock.now - started)")
        #expect(engine.currentTrack?.id == "t1")
        #expect(abs(engine.duration - 2.5) < 0.2, "duration should come from the audio, got \(engine.duration)")
        #expect(engine.error == nil)

        // Pause freezes the clock.
        engine.pause()
        try await Task.sleep(for: .milliseconds(300))
        let frozen = engine.elapsed
        try await Task.sleep(for: .milliseconds(1_200))
        #expect(!engine.isPlaying)
        #expect(abs(engine.elapsed - frozen) < 0.05, "elapsed moved while paused")

        // Seek while still paused so a slow AVPlayer seek completion cannot cross the 0.5 s tail into track 2
        // before the sought position is checked, then resume so track 1 finishes and advances to track 2.
        await engine.seek(to: 2.0)
        #expect(engine.elapsed >= 2.0)
        #expect(engine.currentTrack?.id == "t1")
        engine.play()

        // The preloaded second track starts by itself (gapless-style advance).
        #expect(await waitUntil { engine.currentTrack?.id == "t2" }, "never advanced to the second track")
        #expect(engine.currentIndex == 1)
        #expect(engine.isPlaying)
        #expect(await waitUntil { engine.elapsed > 0.2 && engine.elapsed < 2.0 }, "clock did not restart for track 2")

        // The last track ends: the engine stops, keeps the queue, and play() restarts that track.
        await engine.seek(to: 2.2)
        #expect(await waitUntil { !engine.isPlaying }, "never reported the end of the queue")
        #expect(engine.currentTrack?.id == "t2")
        engine.play()
        #expect(engine.isPlaying)
        #expect(await waitUntil { engine.elapsed > 0.3 }, "replay after the end did not start")

        // Manual next/previous: next is a no-op on the last track; previous early in a track goes back.
        engine.next()
        #expect(engine.currentTrack?.id == "t2")
        engine.previous()   // elapsed is small, so this goes to the previous track
        #expect(engine.currentTrack?.id == "t1")
        #expect(await waitUntil { engine.elapsed > 0.2 })

        engine.stop()
        #expect(engine.currentTrack == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func changingVolumeDuringPlaybackDoesNotCrashOrLeak() async throws {
        let file = try writeTone(named: "volume", seconds: 3, frequency: 440)
        defer { try? FileManager.default.removeItem(at: file) }
        let engine = PlayerEngine(backend: AVQueuePlayerBackend()) { _ in file }
        engine.play([track("v1", duration: 3)])
        #expect(await waitUntil(45) { engine.elapsed > 0.3 }, "elapsed never advanced")

        // Ramp the volume up and down repeatedly while audio is flowing (exercises the real-time gain path).
        for _ in 0..<20 {
            for v in stride(from: 1.0, through: 0.0, by: -0.1) { engine.setVolume(v) }
            for v in stride(from: 0.0, through: 1.0, by: 0.1) { engine.setVolume(v) }
        }
        #expect(abs(engine.volume - 1.0) < 0.001)
        #expect(await waitUntil { engine.elapsed > 0.5 })
        engine.stop()
    }

    /// The risky part of restoring: `AVPlayer` must honor a position requested before the item is ready, and its early
    /// clock (0) must not wipe it. Two real engines stand in for "before" and "after" the app was killed.
    /// The tones last 8 s: a restore within 3 s of the end deliberately starts the track over, so 2 s must be safe.
    @Test(.timeLimit(.minutes(1)))
    func aRestoredTrackResumesFromTheSavedPositionWithRealAudio() async throws {
        let files = [
            "t1": try writeTone(named: "r1", seconds: 8, frequency: 440),
            "t2": try writeTone(named: "r2", seconds: 8, frequency: 660),
        ]
        defer { files.values.forEach { try? FileManager.default.removeItem(at: $0) } }

        // Before the app is "killed": play, move to 2 s, pause, and capture what would be saved.
        let before = PlayerEngine(backend: AVQueuePlayerBackend()) { files[$0.id] }
        before.play([track("t1", duration: 8), track("t2", duration: 8)])
        #expect(await waitUntil(45) { before.elapsed > 0.4 }, "the first run never started")
        // Pause before the seek: a playing AVPlayer can legitimately advance past 2 s while seek awaits.
        before.pause()
        await before.seek(to: 2.0)
        let saved = SavedPlayback(userID: "u", queue: before.queueState, position: before.elapsed)
        before.stop()
        #expect(saved.position == 2.0, "the position that would be saved is \(saved.position)")

        // After "relaunch": a brand-new engine and audio backend restore it.
        let after = PlayerEngine(backend: AVQueuePlayerBackend()) { files[$0.id] }
        await after.restore(saved)
        #expect(!after.isPlaying, "restoring must stay silent")
        #expect(after.currentTrack?.id == "t1")
        #expect(after.elapsed == 2.0)

        // Give AVPlayer time to load and report its early clock: the restored position must hold while paused.
        try await Task.sleep(for: .milliseconds(1_500))
        #expect(after.elapsed == 2.0, "the audio layer's early clock wiped the restored position: \(after.elapsed)")
        #expect(!after.isPlaying)

        // Pressing play must continue from 2 s. Reaching 2.3 s then takes a fraction of a second; restarting from 0
        // would need more than 2.3 s, so the stopwatch tells the two apart.
        let resumed = ContinuousClock.now
        after.play()
        #expect(await waitUntil(15) { after.elapsed > 2.3 }, "playback did not continue (elapsed \(after.elapsed))")
        let took = ContinuousClock.now - resumed
        #expect(took < .seconds(2), "it took \(took) to pass 2.3 s: it restarted from 0 instead of resuming at 2 s")
        #expect(after.elapsed < 4, "it is far beyond the saved position: \(after.elapsed)")

        // The audio really started at 2 s: only about 6 s remain, then the second track follows.
        #expect(await waitUntil(12) { after.currentTrack?.id == "t2" }, "the track did not end about 6 s after resuming")
        after.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnreachableURLReportsAFailureInsteadOfHanging() async {
        let bad = URL(fileURLWithPath: "/nonexistent/ephyrio-\(UUID().uuidString).wav")
        let engine = PlayerEngine(backend: AVQueuePlayerBackend()) { _ in bad }

        engine.play([track("x", duration: 10)])

        #expect(await waitUntil { engine.error != nil }, "a broken file must surface an error")
        #expect(!engine.isPlaying)
        engine.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func multipleBrokenTracksStopWithErrorInsteadOfSkippingEntireQueue() async {
        let engine = PlayerEngine(backend: AVQueuePlayerBackend()) { track in
            URL(fileURLWithPath: "/nonexistent/ephyrio-\(track.id)-\(UUID().uuidString).wav")
        }
        let tracks = (1...6).map { track("bad-\($0)", duration: 10) }

        engine.play(tracks)

        #expect(await waitUntil { !engine.isPlaying && engine.error != nil })
        #expect((engine.currentIndex ?? 99) < PlayerEngine.maxConsecutiveFailures)
        engine.stop()
    }
}
