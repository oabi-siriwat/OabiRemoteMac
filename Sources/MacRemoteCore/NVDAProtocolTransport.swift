import Foundation
import Network
import RemoteProtocol
import Security

/// Network callbacks and the connection are confined to the serial queue.
/// The callback property is locked because clients can replace it independently.
public final class NVDAProtocolTransport: RemoteTransporting, @unchecked Sendable {
    private let callbackLock = NSLock()
    private var callback: (@Sendable (TransportEvent) -> Void)?
    public var onEvent: (@Sendable (TransportEvent) -> Void)? {
        get { callbackLock.withLock { callback } }
        set { callbackLock.withLock { callback = newValue } }
    }

    private let serializer: NewlineDelimitedJSONSerializer
    private let queue = DispatchQueue(label: "net.oabi.remote.relay")
    private var connection: NWConnection?
    private var generation = 0
    private var viable = true
    private var receiveBuffer = Data()
    private static let maxLineBytes = 4 * 1024 * 1024

    public init(serializer: NewlineDelimitedJSONSerializer = .init()) {
        self.serializer = serializer
    }

    public func connect(to configuration: RemoteConnectionConfiguration) async throws {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                self.open(configuration)
                continuation.resume()
            }
        }
    }

    private func open(_ configuration: RemoteConnectionConfiguration) {
        close()
        let attempt = generation
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 5
        tcp.detectDeadLink()
        let tls = NWProtocolTLS.Options()
        configuration.host.withCString { name in
            sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, name)
        }
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let socket = NWConnection(host: NWEndpoint.Host(configuration.host), port: 6837,
                                  using: NWParameters(tls: tls, tcp: tcp))
        connection = socket
        socket.stateUpdateHandler = { [weak self] state in
            guard let self, self.generation == attempt else { return }
            switch state {
            case .ready:
                self.onEvent?(.connected)
                self.receive(attempt)
            case let .failed(error), let .waiting(error):
                self.fail(error)
            case .cancelled:
                self.fail(nil)
            default:
                break
            }
        }
        socket.viabilityUpdateHandler = { [weak self] viable in
            guard let self, self.generation == attempt else { return }
            self.viable = viable
            guard !viable else { return }
            // Wi-Fi gone or changed: a short gap may heal, after that connect again
            self.queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.generation == attempt, !self.viable else { return }
                self.fail(nil)
            }
        }
        socket.start(queue: queue)
    }

    public func send(_ envelope: RemoteEnvelope) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                guard let socket = self.connection else {
                    continuation.resume(throwing: WireError.unavailable)
                    return
                }
                do {
                    let payload = try self.serializer.serialize(envelope)
                    socket.send(content: payload, completion: .contentProcessed { error in
                        if let error { continuation.resume(throwing: error) }
                        else { continuation.resume() }
                    })
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func disconnect() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                self.close()
                continuation.resume()
            }
        }
    }

    private func receive(_ attempt: Int) {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, done, error in
            guard let self, self.generation == attempt else { return }
            if let data {
                self.receiveBuffer.append(data)
                guard self.drainBuffer() else { self.fail(nil); return }
            }
            if done || error != nil { self.fail(error) }
            else { self.receive(attempt) }
        }
    }

    private func drainBuffer() -> Bool {
        while let newline = receiveBuffer.firstIndex(of: 10) {
            guard receiveBuffer.distance(from: receiveBuffer.startIndex, to: newline) <= Self.maxLineBytes else { return false }
            let line = Data(receiveBuffer.prefix(upTo: newline))
            receiveBuffer.removeSubrange(...newline)
            guard !line.isEmpty else { continue }
            do {
                onEvent?(.message(try serializer.deserialize(line)))
            } catch {
                onEvent?(.decodeFailure(error.localizedDescription))
            }
        }
        return receiveBuffer.count <= Self.maxLineBytes
    }

    private func fail(_ error: NWError?) {
        close()
        if case .some(.tls(_)) = error {
            onEvent?(.tlsFailure)
        } else {
            onEvent?(.disconnected(error?.localizedDescription))
        }
    }

    private func close() {
        generation += 1
        viable = true
        connection?.stateUpdateHandler = nil
        connection?.viabilityUpdateHandler = nil
        connection?.cancel()
        connection = nil
        receiveBuffer.removeAll()
    }
}

extension NWProtocolTCP.Options {
    /// The system default notices a silently dead link only after about two hours; here it takes under a minute.
    func detectDeadLink() {
        enableKeepalive = true
        keepaliveIdle = 30
        keepaliveInterval = 5
        keepaliveCount = 4
        connectionDropTime = 30
    }
}
