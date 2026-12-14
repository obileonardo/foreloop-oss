import Foundation

public struct TerminalShortcut: Codable, Equatable, Sendable {
    public enum Modifier: String, Codable, CaseIterable, Sendable {
        case control, option, shift, command
    }

    public let keyCode: UInt16
    public let key: String
    public let modifiers: [Modifier]

    public init(keyCode: UInt16, key: String, modifiers: [Modifier]) {
        self.keyCode = keyCode
        self.key = key
        self.modifiers = modifiers
    }

    public var isValid: Bool {
        key.count == 1 && keyCode < 128 && (modifiers.contains(.command) || modifiers.contains(.control))
            && Set(modifiers).count == modifiers.count
    }

    public func usesSameKeys(as other: Self) -> Bool {
        keyCode == other.keyCode && Set(modifiers) == Set(other.modifiers)
    }
}
