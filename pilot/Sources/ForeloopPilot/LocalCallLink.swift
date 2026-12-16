import Foundation
import ForeloopCore
import Network

/// A single peer on IPv4 loopback. No Bonjour, relay, remote address field or background reconnect.
@MainActor
final class LocalCallLink {
    var invitationReady: (CallInvite) -> Void = { _ in }
    var connected: () -> Void = {}
    var received: (CallMessage) -> Void = { _ in }
    var disconnected: () -> Void = {}

    private var listener: NWListener?
    private var peer: NWConnection?
    private var pending = 0
    private var closed = false

    func listen() throws {
        let config = NWParameters.tcp
        config.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let server = try NWListener(using: config)
        listener = server
        server.stateUpdateHandler = { [weak self, weak server] state in
            Task { @MainActor in
                guard let self, let server, self.listener === server else { return }
                switch state {
                case .ready:
                    guard let port = server.port, let invite = CallInvite(port: port.rawValue) else { return self.fail() }
                    self.invitationReady(invite)
                case .failed, .cancelled: self.fail()
                default: break
                }
            }
        }
        server.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self, !self.closed, self.peer == nil,
                      case .hostPort(.ipv4(.loopback), _) = connection.endpoint else {
                    connection.cancel()
                    return
                }
                self.listener?.cancel()
                self.listener = nil
                self.attach(connection)
            }
        }
        server.start(queue: .main)
    }

    func join(_ invite: CallInvite) {
        guard let port = NWEndpoint.Port(rawValue: invite.port) else { return fail() }
        attach(NWConnection(host: .ipv4(.loopback), port: port, using: .tcp))
    }

    private func attach(_ connection: NWConnection) {
        peer = connection
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                switch state {
                case .ready:
                    self.connected()
                    self.read()
                case .failed, .waiting, .cancelled: self.fail()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func read(length: Int? = nil) {
        let count = length ?? 4
        peer?.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] bytes, _, _, error in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                guard let bytes, bytes.count == count, error == nil else { return self.fail() }
                if length == nil {
                    guard let next = CallMessage.length(bytes) else { return self.fail() }
                    self.read(length: next)
                } else {
                    guard let message = try? JSONDecoder().decode(CallMessage.self, from: bytes) else { return self.fail() }
                    self.received(message)
                    if !self.closed { self.read() }
                }
            }
        }
    }

    func send(_ message: CallMessage) {
        guard !closed, let peer else { return }
        // Drop stale audio under load. Never enqueue an unbounded terminal history.
        if case .sound = message, pending >= 4 { return }
        guard pending < 8, let bytes = message.packet() else { return fail() }
        pending += 1
        peer.send(content: bytes, completion: .contentProcessed { [weak self] error in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                self.pending -= 1
                if error != nil { self.fail() }
            }
        })
    }

    private func fail() {
        guard !closed else { return }
        close()
        disconnected()
    }

    /// Closes once the other side has been sent the reason.
    func close(saying reason: CallMessage) {
        guard !closed, let peer, let bytes = reason.packet() else { return close() }
        self.peer = nil
        close()
        peer.send(content: bytes, completion: .contentProcessed { _ in peer.cancel() })
    }

    func close() {
        closed = true
        listener?.cancel()
        peer?.cancel()
        peer = nil
        listener = nil
    }
}
