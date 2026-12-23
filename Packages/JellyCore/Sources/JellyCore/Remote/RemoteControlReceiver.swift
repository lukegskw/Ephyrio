import Foundation
import Observation

public protocol RemoteSocketTransport: Sendable {
    func connect(request: URLRequest) -> AsyncStream<Data>
    func sendText(_ text: String) async
    func disconnect() async
}

public actor URLSessionRemoteSocketTransport: RemoteSocketTransport {
    private nonisolated let urlSession: URLSession
    private var socket: URLSessionWebSocketTask?

    public init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    public nonisolated func connect(request: URLRequest) -> AsyncStream<Data> {
        AsyncStream { continuation in
            let task = Task {
                let socket = urlSession.webSocketTask(with: request)
                await self.install(socket)
                socket.resume()
                _ = try? await socket.send(.string(#"{"MessageType":"KeepAlive"}"#))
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
    @ObservationIgnored private let keepAliveInterval: TimeInterval
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    public init(
        transport: (any RemoteSocketTransport)? = nil,
        keepAliveInterval: TimeInterval = 30,
        reconnectDelay: @escaping @Sendable (Int) async throws -> Void = { attempt in
            try await Task.sleep(for: .seconds(min(30, 2 * max(1, attempt))))
        }
    ) {
        self.transport = transport ?? URLSessionRemoteSocketTransport()
        self.keepAliveInterval = max(0.05, keepAliveInterval)
        self.reconnectDelay = reconnectDelay
    }

    public func start(
        reportCapabilities: @escaping @Sendable () async throws -> Void,
        webSocketRequest: @escaping @Sendable () -> URLRequest?,
        loadTracks: @escaping @Sendable ([String]) async throws -> [Track],
        player: PlayerEngine
    ) {
        task?.cancel()
        heartbeatTask?.cancel()
        heartbeatTask = nil
        generation += 1
        let currentGeneration = generation
        task = Task { @MainActor [weak self] in
            await self?.run(
                generation: currentGeneration,
                reportCapabilities: reportCapabilities,
                webSocketRequest: webSocketRequest,
                loadTracks: loadTracks,
                player: player
            )
        }
    }

    public func stop() {
        generation += 1
        task?.cancel()
        task = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        let transport = transport
        Task { await transport.disconnect() }
        isConnected = false
    }

    private func run(
        generation: Int,
        reportCapabilities: @escaping @Sendable () async throws -> Void,
        webSocketRequest: @escaping @Sendable () -> URLRequest?,
        loadTracks: @escaping @Sendable ([String]) async throws -> [Track],
        player: PlayerEngine
    ) async {
        var attempt = 0
        while !Task.isCancelled, generation == self.generation {
            _ = try? await reportCapabilities()
            guard !Task.isCancelled, generation == self.generation else { break }
            guard let request = webSocketRequest() else {
                attempt += 1
                do {
                    try await reconnectDelay(attempt)
                } catch {
                    break
                }
                continue
            }
            let stream = transport.connect(request: request)
            isConnected = true
            var heartbeat = startHeartbeat(
                generation: generation,
                interval: keepAliveInterval,
                reportsCapabilities: true,
                sendsImmediately: true,
                reportCapabilities: reportCapabilities
            )
            var acknowledged = false
            for await data in stream {
                guard !Task.isCancelled, generation == self.generation else { break }
                attempt = 0
                guard let message = RemoteControlParser.parse(data) else { continue }
                switch message {
                case .forceKeepAlive(let serverTimeout):
                    await transport.sendText(#"{"MessageType":"KeepAlive"}"#)
                    if !acknowledged {
                        acknowledged = true
                        _ = try? await reportCapabilities()
                    }
                    let updated = max(5, min(keepAliveInterval, serverTimeout / 2))
                    heartbeat = startHeartbeat(
                        generation: generation,
                        interval: updated,
                        reportsCapabilities: false,
                        sendsImmediately: false,
                        reportCapabilities: reportCapabilities
                    )
                default:
                    await handle(message, loadTracks: loadTracks, player: player, generation: generation)
                }
            }
            if generation == self.generation {
                heartbeat.cancel()
                heartbeatTask = nil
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
            heartbeatTask?.cancel()
            heartbeatTask = nil
            isConnected = false
        }
    }

    private func startHeartbeat(
        generation: Int,
        interval: TimeInterval,
        reportsCapabilities: Bool,
        sendsImmediately: Bool,
        reportCapabilities: @escaping @Sendable () async throws -> Void
    ) -> Task<Void, Never> {
        heartbeatTask?.cancel()
        let transport = transport
        let task = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, generation == self.generation else { return }
            if reportsCapabilities {
                _ = try? await reportCapabilities()
            }
            guard !Task.isCancelled, generation == self.generation else { return }
            if sendsImmediately {
                await transport.sendText(#"{"MessageType":"KeepAlive"}"#)
            }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(interval))
                } catch {
                    break
                }
                guard !Task.isCancelled, generation == self.generation else { break }
                await transport.sendText(#"{"MessageType":"KeepAlive"}"#)
            }
        }
        heartbeatTask = task
        return task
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
        case .forceKeepAlive:
            break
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
