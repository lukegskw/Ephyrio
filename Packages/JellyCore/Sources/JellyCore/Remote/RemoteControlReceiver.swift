import Foundation
import Observation

public protocol RemoteSocketTransport: Sendable {
    func connect(url: URL) -> AsyncStream<Data>
    func sendText(_ text: String) async
    func disconnect() async
}

public actor URLSessionRemoteSocketTransport: RemoteSocketTransport {
    private nonisolated let urlSession: URLSession
    private var socket: URLSessionWebSocketTask?

    public init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    public nonisolated func connect(url: URL) -> AsyncStream<Data> {
        AsyncStream { continuation in
            let task = Task {
                let socket = urlSession.webSocketTask(with: url)
                await self.install(socket)
                socket.resume()
                do {
                    while !Task.isCancelled {
                        let message = try await socket.receive()
                        switch message {
                        case .data(let data):
                            continuation.yield(data)
                        case .string(let text):
                            continuation.yield(Data(text.utf8))
                        @unknown default:
                            break
                        }
                    }
                } catch {}
                continuation.finish()
                await self.remove(socket)
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    private func install(_ task: URLSessionWebSocketTask) {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = task
    }

    private func remove(_ task: URLSessionWebSocketTask) {
        if socket === task {
            socket = nil
        }
    }

    public func sendText(_ text: String) async {
        guard let socket else { return }
        _ = try? await socket.send(.string(text))
    }

    public func disconnect() async {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }
}

@MainActor
@Observable
public final class RemoteControlReceiver {
    public private(set) var isConnected = false

    @ObservationIgnored private let transport: any RemoteSocketTransport
    @ObservationIgnored private let reconnectDelay: @Sendable (Int) async throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    public init(
        transport: (any RemoteSocketTransport)? = nil,
        reconnectDelay: @escaping @Sendable (Int) async throws -> Void = { attempt in
            try await Task.sleep(for: .seconds(min(30, 2 * max(1, attempt))))
        }
    ) {
        self.transport = transport ?? URLSessionRemoteSocketTransport()
        self.reconnectDelay = reconnectDelay
    }

    public func start(
        reportCapabilities: @escaping @Sendable () async throws -> Void,
        webSocketURL: @escaping @Sendable () -> URL?,
        loadTracks: @escaping @Sendable ([String]) async throws -> [Track],
        player: PlayerEngine
    ) {
        task?.cancel()
        generation += 1
        let currentGeneration = generation
        task = Task { @MainActor [weak self] in
            await self?.run(
                generation: currentGeneration,
                reportCapabilities: reportCapabilities,
                webSocketURL: webSocketURL,
                loadTracks: loadTracks,
                player: player
            )
        }
    }

    public func stop() {
        generation += 1
        task?.cancel()
        task = nil
        let transport = transport
        Task { await transport.disconnect() }
        isConnected = false
    }

    private func run(
        generation: Int,
        reportCapabilities: @escaping @Sendable () async throws -> Void,
        webSocketURL: @escaping @Sendable () -> URL?,
        loadTracks: @escaping @Sendable ([String]) async throws -> [Track],
        player: PlayerEngine
    ) async {
        var attempt = 0
        while !Task.isCancelled, generation == self.generation {
            _ = try? await reportCapabilities()
            guard !Task.isCancelled, generation == self.generation else { break }
            guard let url = webSocketURL() else {
                attempt += 1
                do {
                    try await reconnectDelay(attempt)
                } catch {
                    break
                }
                continue
            }
            let stream = transport.connect(url: url)
            isConnected = true
            for await data in stream {
                guard !Task.isCancelled, generation == self.generation else { break }
                guard let message = RemoteControlParser.parse(data) else { continue }
                await handle(message, loadTracks: loadTracks, player: player, generation: generation)
            }
            if generation == self.generation {
                isConnected = false
            }
            guard !Task.isCancelled, generation == self.generation else { break }
            attempt += 1
            do {
                try await reconnectDelay(attempt)
            } catch {
                break
            }
        }
        if generation == self.generation {
            isConnected = false
        }
    }

    private func handle(
        _ message: RemoteControlMessage,
        loadTracks: @escaping @Sendable ([String]) async throws -> [Track],
        player: PlayerEngine,
        generation: Int
    ) async {
        switch message {
        case .keepAlive:
            await transport.sendText(#"{"MessageType":"KeepAlive"}"#)
        case .play(let command, let itemIDs, let startIndex, let startPositionSeconds):
            guard let tracks = try? await loadTracks(itemIDs), !tracks.isEmpty,
                  !Task.isCancelled, generation == self.generation else { return }
            switch command {
            case .playNow:
                player.play(tracks, startingAt: startIndex ?? 0)
                if let position = startPositionSeconds, position > 0.5 {
                    await player.seek(to: position)
                }
            case .playNext:
                player.playNext(tracks)
            case .playLast:
                player.addToQueue(tracks)
            }
        case .playstate(let command, let seekSeconds):
            switch command {
            case .playPause:
                player.togglePlayPause()
            case .pause:
                player.pause()
            case .unpause:
                player.play()
            case .stop:
                player.stop()
            case .nextTrack:
                player.next()
            case .previousTrack:
                player.previous()
            case .seek:
                if let seconds = seekSeconds, seconds.isFinite {
                    await player.seek(to: seconds)
                }
            }
        }
    }
}
