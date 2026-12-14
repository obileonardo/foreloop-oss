import Foundation

/// The terminal type a pane announces in `TERM` (D-048). The Shell Space and the Quick Terminal say
/// `xterm-256color`, as Terminal.app does: every Mac and nearly every server knows it, so `sudo`, `ssh` and
/// containers, which drop or never see the description inside Foreloop, still work. Agent CLI Spaces keep Ghostty's
/// own `xterm-ghostty`, which describes everything the terminal can draw.
public enum TerminalType {
    public static let shell = "xterm-256color"

    /// The `TERM` to set for a pane, or nil to keep Ghostty's own.
    /// - Parameter interactiveShell: whether the pane runs the person's login shell (the Shell Space, one of its
    ///   profiles or the Quick Terminal) rather than an agent CLI or a one-off command.
    public static func override(interactiveShell: Bool) -> String? {
        interactiveShell ? shell : nil
    }
}
