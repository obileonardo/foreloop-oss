import Foundation
import ForeloopCore

/// Only pass Foreloop's own copy here. Never translate shell output, saved keys or user names.
enum InterfaceLanguage {
    static func text(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    static func format(_ key: String, _ value: String) -> String {
        String.localizedStringWithFormat(text(key), value)
    }

    static func switchTo(_ name: String) -> String {
        format("Switch to %@", name)
    }
}

extension SystemMemory {
    var localizedAmount: String {
        String.localizedStringWithFormat(InterfaceLanguage.text("%@ of %@ GB"), usedGigabytesText, totalGigabytesText)
    }
}
