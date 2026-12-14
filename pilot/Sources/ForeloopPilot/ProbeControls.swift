import AppKit
import ApplicationServices
import ForeloopCore

@MainActor
struct ProbeControls {
    let window: NSWindow

    /// Load SwiftUI's virtual controls while the main run loop can serve the native accessibility client.
    static func exposeNativeHierarchy() async {
        await Task.detached {
            let app = AXUIElementCreateApplication(getpid())
            AXUIElementSetMessagingTimeout(app, 1)
            var windows: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows) == .success {
                for root in windows as? [AXUIElement] ?? [] {
                    var children: CFTypeRef?
                    _ = AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &children)
                }
            }
        }.value
    }

    func element(_ name: String, enabledOnly: Bool = false) async throws -> NSObject {
        var names = [String]()
        for attempt in 0..<25 {
            for root in [window.attachedSheet?.contentView, window.contentView].compactMap({ $0 }) {
                var seen = Set<ObjectIdentifier>()
                if let item = find(name, in: root, enabledOnly: enabledOnly, seen: &seen, buttons: &names, collect: attempt == 24) { return item }
            }
            try await Task.sleep(for: .milliseconds(140))
        }
        let visible = Set(names).sorted().prefix(35).joined(separator: ", ")
        throw TerminalInteractionProbe.Failure("Missing visible control \(name). Buttons [\(visible)]")
    }

    func press(_ name: String) async throws {
        let item = try await element(name, enabledOnly: true)
        guard item.responds(to: NSSelectorFromString("accessibilityPerformPress")) else {
            throw TerminalInteractionProbe.Failure("Control cannot be pressed: \(name)")
        }
        // Segmented controls can update selection even when AppKit returns false. Probes check the resulting state.
        _ = item.value(forKey: "accessibilityPerformPress")
        try await Task.sleep(for: .milliseconds(140))
    }

    private func find(_ name: String, in node: NSObject, enabledOnly: Bool, seen: inout Set<ObjectIdentifier>,
                      buttons: inout [String], collect: Bool) -> NSObject? {
        guard seen.count < 4_096, seen.insert(ObjectIdentifier(node)).inserted else { return nil }
        let role = string(node, "accessibilityRole")
        guard !(node is ForeloopTerminalView) else { return nil }
        if role == "AXTextArea" && string(node, "accessibilityIdentifier") != name { return nil }
        let keys = ["accessibilityIdentifier", "accessibilityLabel", "accessibilityTitle"]
        let labels = keys.compactMap { string(node, $0) }
        if labels.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            if !enabledOnly || (value(node, "isAccessibilityEnabled") as? Bool) != false { return node }
        }
        if !enabledOnly, role == "AXStaticText", string(node, "accessibilityValue")?.caseInsensitiveCompare(name) == .orderedSame {
            return node
        }
        if collect && role == "AXButton", let label = labels.first(where: { !$0.isEmpty }) {
            buttons.append(SafetyGuards.redactSecrets(in: String(label.prefix(80))))
        }
        var children = value(node, "accessibilityChildren") as? [NSObject] ?? []
        if children.isEmpty { children = value(node, "accessibilityChildrenInNavigationOrder") as? [NSObject] ?? [] }
        if let view = node as? NSView { children += view.subviews }
        for child in children {
            if let item = find(name, in: child, enabledOnly: enabledOnly, seen: &seen, buttons: &buttons, collect: collect) { return item }
        }
        return nil
    }

    private func value(_ object: NSObject, _ key: String) -> Any? {
        object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
    }

    private func string(_ object: NSObject, _ key: String) -> String? {
        let result = value(object, key)
        return result as? String ?? (result as? NSAttributedString)?.string
    }
}
