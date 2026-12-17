import CryptoKit
import Foundation

/// Local Test calls have no directory or persistent identities. The invite never travels over the socket.
public struct CallInvite: Equatable, Sendable {
    public let port: UInt16
    private let secret: UUID

    public init?(port: UInt16) {
        guard port >= 1024 else { return nil }
        self.port = port
        secret = UUID()
    }

    public init?(code: String) {
        let parts = code.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let port = UInt16(parts[0]), port >= 1024,
              let secret = UUID(uuidString: String(parts[1])) else { return nil }
        self.port = port
        self.secret = secret
    }

    public var code: String { "\(port).\(secret.uuidString)" }

    private var key: SymmetricKey { SymmetricKey(data: Data(secret.uuidString.utf8)) }

    private func challenge(_ nonce: UUID, guest: String?) -> Data {
        Data((nonce.uuidString + (guest.map { "/join/" + $0 } ?? "/host")).utf8)
    }

    public func proof(_ nonce: UUID, guest: String? = nil) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: challenge(nonce, guest: guest), using: key))
    }

    public func verifies(_ proof: Data, nonce: UUID, guest: String? = nil) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: challenge(nonce, guest: guest), using: key)
    }
}

public enum CallMessage: Codable, Sendable, Equatable {
    case challenge(UUID, Data)
    case join(String, Data)
    case admitted(String)
    case declined
    case mic(Bool)
    case sound(rate: Int, pcm: Data)
    case cast(String)
    case stopped

    public static let maximumFrame = 128 * 1024
    public static func length(_ header: Data) -> Int? {
        guard header.count == 4 else { return nil }
        let n = header.reduce(0) { ($0 << 8) | Int($1) }
        return (1...maximumFrame).contains(n) ? n : nil
    }

    public func packet() -> Data? {
        guard let data = try? JSONEncoder().encode(self), data.count <= Self.maximumFrame else { return nil }
        var count = UInt32(data.count).bigEndian
        return withUnsafeBytes(of: &count) { Data($0) } + data
    }

    public static func name(_ candidate: String) -> String {
        let filtered = candidate.unicodeScalars.filter { !$0.properties.isBidiControl &&
            !CharacterSet.controlCharacters.contains($0) }
        let text = String(filtered.prefix(28)).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? String(UUID().uuidString.prefix(8)) : text
    }

    /// Forward visible text only. Fail closed on oversized frames, hidden buffers and private key fragments.
    public static func preview(_ rows: [String], secure: Bool, atBottom: Bool) -> String? {
        guard !secure, atBottom, !rows.isEmpty, rows.count <= 250 else { return nil }
        let text = rows.joined(separator: "\n")
        guard text.utf8.count <= 48 * 1024,
              !text.localizedCaseInsensitiveContains("PRIVATE KEY-----") else { return nil }
        let filtered = String(text.unicodeScalars.filter {
            !$0.properties.isBidiControl && ($0 == "\n" || !CharacterSet.controlCharacters.contains($0))
        })
        let safe = SafetyGuards.redactSecrets(in: filtered)
        guard !safe.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              CallMessage.cast(safe).packet() != nil else { return nil }
        return safe
    }

    /// A shared pane's rows down to the last one with text. The rows below it are the unused part of the terminal.
    public static func visibleRows(_ frame: String) -> String {
        let rows = frame.split(separator: "\n", omittingEmptySubsequences: false)
        let last = rows.lastIndex { $0.contains { !$0.isWhitespace } } ?? -1
        return rows[...last].joined(separator: "\n")
    }

    /// The type size that fits a line set at `size` into the width there is. It only ever makes it smaller.
    public static func fontSize(_ size: Double, lineWidth: Double, available: Double) -> Double {
        guard lineWidth > available, available > 0 else { return size }
        return max(4, (size * available / lineWidth * 10).rounded(.down) / 10)
    }

    public static func validAudio(rate: Int, pcm: Data) -> Bool {
        (8_000...192_000).contains(rate) && (2...32_768).contains(pcm.count) && pcm.count.isMultiple(of: 2)
    }
}

/// Two participants on one screen. No listener, media, terminal, or persistent identity.
public struct PairingPreview: Sendable {
    public enum Phase: Sendable { case comparing, guestConfirmed, paired, expired, revoked }
    public private(set) var phase = Phase.comparing
    private let started: Date
    private let deadline: ContinuousClock.Instant
    public let expires: Date
    public let hostCode: String
    public let guestCode: String

    public init(now: Date = Date()) throws {
        started = now
        deadline = .now.advanced(by: .seconds(120))
        expires = now.addingTimeInterval(120)
        let host = Curve25519.KeyAgreement.PrivateKey()
        let guest = Curve25519.KeyAgreement.PrivateKey()
        func display(_ secret: SharedSecret) -> String {
            let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self,
                salt: Data("Foreloop pairing preview".utf8),
                sharedInfo: host.publicKey.rawRepresentation + guest.publicKey.rawRepresentation, outputByteCount: 3)
            return key.withUnsafeBytes { bytes in bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }
        }
        hostCode = try display(host.sharedSecretFromKeyAgreement(with: guest.publicKey))
        guestCode = try display(guest.sharedSecretFromKeyAgreement(with: host.publicKey))
    }

    public func status(at date: Date) -> Phase {
        switch phase {
        case .comparing, .guestConfirmed:
            date < started || date >= expires || ContinuousClock.now >= deadline ? .expired : phase
        default: phase
        }
    }

    public mutating func expireIfNeeded(now: Date = Date()) {
        if status(at: now) == .expired { phase = .expired }
    }

    public mutating func confirmGuest(_ code: String, now: Date = Date()) {
        expireIfNeeded(now: now)
        guard phase == .comparing else { return }
        phase = code == hostCode ? .guestConfirmed : .revoked
    }

    public mutating func confirmHost(now: Date = Date()) {
        expireIfNeeded(now: now)
        guard phase == .guestConfirmed else { return }
        phase = hostCode == guestCode ? .paired : .revoked
    }

    public mutating func revoke() { phase = .revoked }
}
