import Foundation
import os

/// The WebSocket to a running Soloist. Incoming messages arrive as an `AsyncStream` of events.
nonisolated final class SoloistConnection: Sendable {
    let events: AsyncStream<SoloistEvent>
    private let continuation: AsyncStream<SoloistEvent>.Continuation
    private let task: URLSessionWebSocketTask
    private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "soloist-ws")

    init(url: URL, session: URLSession = .shared) {
        (events, continuation) = AsyncStream.makeStream(of: SoloistEvent.self)
        task = session.webSocketTask(with: url)
    }

    func open() {
        task.resume()
        receiveNext()
    }

    func send(_ command: SoloistCommand) async throws {
        try await task.send(.string(command.encoded()))
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
        continuation.finish()
    }

    private func receiveNext() {
        task.receive { [self] result in
            switch result {
            case .success(let message):
                let data: Data
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: data = Data()
                }
                do {
                    let event = try SoloistEvent.decode(data)
                    if case .unknown(let type) = event {
                        Self.log.notice("Unknown Soloist message type \(type, privacy: .public)")
                    }
                    continuation.yield(event)
                } catch {
                    Self.log.error("Unreadable Soloist message: \(String(decoding: data.prefix(300), as: UTF8.self), privacy: .public)")
                }
                receiveNext()
            case .failure(let error):
                Self.log.info("Soloist socket closed: \(error.localizedDescription, privacy: .public)")
                continuation.finish()
            }
        }
    }
}
