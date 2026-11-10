import Foundation
import Observation

/// Saves the queue and the position so the app can pick up where it left off (`PlayerEngine.restore`).
///
/// When it saves: shortly after the queue, play/pause state or position jumps change (a short wait merges bursts of
/// edits into one write), every 10 s while playing (the position moves without any change to observe), and at once
/// on `flushNow()` (call it when the app goes to the background). An empty queue deletes the saved file, which is also
/// how signing out wipes it. Nothing is saved while no one is signed in.
///
/// Call `start()` only *after* trying to restore: at launch the engine's queue is empty, and an eager persister would
/// delete the very state that is about to be restored.
@MainActor
public final class PlaybackStatePersister {
    private let engine: PlayerEngine
    private let store: PlaybackStateStore
    private let userID: @MainActor () -> String?
    private let progressInterval: Duration
    private let debounce: Duration
    private var isStarted = false
    private var pendingSave: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    /// - Parameter userID: who is signed in, or nil. The saved state is tagged with it.
    public init(
        engine: PlayerEngine,
        store: PlaybackStateStore,
        progressInterval: Duration = .seconds(10),
        debounce: Duration = .seconds(1),
        userID: @escaping @MainActor () -> String?
    ) {
        self.engine = engine
        self.store = store
        self.progressInterval = progressInterval
        self.debounce = debounce
        self.userID = userID
    }

    /// Starts watching the engine and saves the current state right away.
    public func start() {
        guard !isStarted else { return }
        isStarted = true
        saveNow()
        updateTimer()
        observe()
    }

    /// Stops watching. Does not delete what was saved.
    public func stop() {
        isStarted = false
        pendingSave?.cancel()
        timer?.cancel()
        pendingSave = nil
        timer = nil
    }

    /// Saves immediately, skipping the short wait. For app backgrounding and sign-out.
    public func flushNow() {
        pendingSave?.cancel()
        pendingSave = nil
        saveNow()
    }

    // MARK: Observing

    private func observe() {
        guard isStarted else { return }
        withObservationTracking {
            _ = engine.queueState          // any change to the order, current entry, shuffle or repeat
            _ = engine.isPlaying
            _ = engine.positionEpoch       // seeks and restarts
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isStarted else { return }
                self.scheduleSave()
                self.updateTimer()
                self.observe()
            }
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: self?.debounce ?? .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func updateTimer() {
        guard engine.isPlaying else {
            timer?.cancel()
            timer = nil
            return
        }
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.progressInterval ?? .seconds(10))
                guard !Task.isCancelled, let self else { return }
                self.saveNow()
            }
        }
    }

    // MARK: Writing

    private func saveNow() {
        guard isStarted else { return }
        if engine.queueState.isEmpty {
            store.clear()
            return
        }
        guard let userID = userID() else { return }
        store.save(SavedPlayback(userID: userID, queue: engine.queueState, position: engine.elapsed))
    }
}
