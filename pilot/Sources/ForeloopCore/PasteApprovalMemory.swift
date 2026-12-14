import CryptoKit
import Foundation

/// Lives for the lifetime of one terminal pane. Clipboard text itself is never retained.
public struct PasteApprovalMemory {
    private struct Key: Hashable {
        let digest: SHA256.Digest
        let directory: String
    }

    private var expiry: [Key: Date] = [:]

    public init() {}

    public static func canRemember(_ text: String) -> Bool {
        text.contains(where: \.isNewline)
            && !SafetyGuards.requiresPrivilegePasteApproval(text)
            && !text.unicodeScalars.contains { scalar in
                switch scalar {
                case "\t", "\r", "\n": false
                default: CharacterSet.controlCharacters.contains(scalar)
                }
            }
    }

    public func contains(_ text: String, in directory: String, now: Date = .now) -> Bool {
        guard Self.canRemember(text),
              let deadline = expiry[Key(digest: SHA256.hash(data: Data(text.utf8)), directory: directory)] else { return false }
        return deadline > now
    }

    public mutating func remember(_ text: String, in directory: String, now: Date = .now) {
        removeExpired(at: now)
        guard Self.canRemember(text) else { return }
        expiry[Key(digest: SHA256.hash(data: Data(text.utf8)), directory: directory)] = now.addingTimeInterval(24 * 60 * 60)
    }

    private mutating func removeExpired(at now: Date) {
        expiry = expiry.filter { $0.value > now }
    }
}
