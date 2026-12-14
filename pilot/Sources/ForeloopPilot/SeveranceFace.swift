import AppKit
import CoreText
import SwiftUI

/// The Severance screen's chrome face (#94): IBM 3270, the closest open terminal face to the show's MDR type, bundled
/// with its BSD 3-Clause licence (`Resources/Fonts/3270-LICENSE.txt`). Headers, bins, readings, dialogs and labels use
/// it; the terminal keeps the person's own font.
enum SeveranceFace {
    static let name = "3270-Regular"

    /// Makes the bundled face available to this process. Called once at launch.
    static func register() {
        guard let url = Bundle.module.url(forResource: "3270-Regular", withExtension: "otf", subdirectory: "Fonts") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    /// The face at a size, or the system's monospaced face if it failed to load.
    static func font(_ size: CGFloat) -> Font {
        NSFont(name: name, size: size) == nil ? .system(size: size, weight: .medium, design: .monospaced) : .custom(name, fixedSize: size)
    }
}
