import Foundation
import Network

/// Real Telnet transport (TCP 24) on Network.framework. Compile-checked only: tests use a fake transport;
/// live tests need the user's go-ahead and only target RX 10.0.0.53.
public struct NWTelnetTransport: TelnetTransport {
    public static let defaultPort: UInt16 = 24
    public let port: UInt16

    public init(port: UInt16 = NWTelnetTransport.defaultPort) { self.port = port }

    public func run(host: String, commands: [String], timeout: Duration) async throws -> String {
        let job = TelnetJob(host: host, port: port, commands: commands, timeout: timeout)
        return try await withTaskCancellationHandler {
            try await job.run()
        } onCancel: {
            job.cancel()
        }
    }
}

/// One connection. All state is confined to `queue`.
private final class TelnetJob: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.naranjo.pantallas.telnet")
    private let host: String
    private let connection: NWConnection
    private let timeoutSeconds: Double
    private var session: TelnetSession
    private var continuation: CheckedContinuation<String, Error>?
    private var finished = false

    init(host: String, port: UInt16, commands: [String], timeout: Duration) {
        self.host = host
        self.session = TelnetSession(commands: commands)
        let components = timeout.components
        self.timeoutSeconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        self.connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 24, using: .tcp)
    }

    func run() async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            queue.async {
                if self.finished {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                self.start()
            }
        }
    }

    func cancel() {
        queue.async { self.finish(.failure(CancellationError())) }
    }

    private func start() {
        connection.stateUpdateHandler = { [self] state in
            switch state {
            case .ready:
                receiveLoop()
            case .failed(let error), .waiting(let error):
                finish(.failure(PantallasError.connectionFailed(host: host, reason: error.localizedDescription)))
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeoutSeconds) { [self] in finishWithOutput() }
    }

    private func receiveLoop() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [self] data, _, isComplete, error in
            if let data, !data.isEmpty {
                let reply = session.receive(data)
                if !reply.isEmpty { connection.send(content: reply, completion: .contentProcessed { _ in }) }
            }
            if error != nil || isComplete {
                if !session.didLogin, let error {
                    finish(.failure(PantallasError.connectionFailed(host: host, reason: error.localizedDescription)))
                } else {
                    finishWithOutput()
                }
                return
            }
            receiveLoop()
        }
    }

    /// The device closed the connection (normal end) or the time limit passed.
    private func finishWithOutput() {
        finish(session.didLogin ? .success(session.output) : .failure(PantallasError.noLoginPrompt(host: host)))
    }

    private func finish(_ result: Result<String, Error>) {
        guard !finished else { return }
        finished = true
        connection.cancel()
        continuation?.resume(with: result)
        continuation = nil
    }
}
