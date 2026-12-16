import Foundation
import ForeloopCore
import os

/// Only pass Foreloop's own copy here. Never translate shell output, saved keys or user names.
enum InterfaceLanguage {
    static func text(_ key: String) -> String {
        if probing, Bundle.main.localizedString(forKey: key, value: "\u{0}", table: nil) == "\u{0}" {
            untranslated.withLock { _ = $0.insert(key) }
        }
        return Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    private static let probing = ProcessInfo.processInfo.arguments.contains("--probe-ui-audit")
    /// Every phrase an interface audit drew that the language tables lack. `check-localizations.py` reads only literals.
    static let untranslated = OSAllocatedUnfairLock(initialState: Set<String>())

    static func format(_ key: String, _ values: String...) -> String {
        String(format: text(key), locale: .current, arguments: values)
    }

    /// A control's spoken name with the thing it acts on, where the same control stands in several rows.
    static func spoken(_ name: String, about subject: String?) -> String {
        guard let subject, !subject.isEmpty, subject != name else { return name }
        return String.localizedStringWithFormat(text("%@: %@"), name, subject)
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
