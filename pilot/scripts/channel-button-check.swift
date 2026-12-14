import AppKit

@MainActor
final class ButtonCheck: NSObject, NSApplicationDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 285),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let code = String(Int.random(in: 100_000...999_999))
    private let nonce = UUID().uuidString
    private let status = NSTextField(labelWithString: "")
    private let button = NSButton(title: "Record check", target: nil, action: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard CommandLine.arguments.count == 2 else { NSApp.terminate(nil); return }
        window.title = "Foreloop Button Check"
        window.isReleasedWhenClosed = false
        window.center()
        status.stringValue = "Check code " + code
        status.font = NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .semibold)
        status.alignment = .center
        status.setAccessibilityLabel(status.stringValue)
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.target = self
        button.action = #selector(record)
        let stack = NSStackView(views: [status, button])
        stack.orientation = .vertical
        stack.spacing = 30
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let content = window.contentView else { NSApp.terminate(nil); return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                                     stack.centerYAnchor.constraint(equalTo: content.centerYAnchor)])
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func record() {
        guard button.isEnabled else { return }
        let record = Data((code + " " + nonce + "\n").utf8)
        do {
            try record.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .withoutOverwriting)
            button.isEnabled = false
            status.stringValue = "Recorded " + code
            status.setAccessibilityLabel(status.stringValue)
        } catch { status.stringValue = "Unable to record" }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
enum Fixture {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = ButtonCheck()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
