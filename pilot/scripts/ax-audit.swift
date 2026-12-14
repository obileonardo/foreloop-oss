// Reads Foreloop's accessibility tree from outside the app, as VoiceOver does, while the app's
// --probe-accessibility steps through each layout, Look and state.
// Usage: swift scripts/ax-audit.swift <ForeloopPilot.app> <probe dir>
// Needs Accessibility permission for the process that runs it. Exits with the app's exit status.
// The Tab order is walked only while Keyboard navigation is on (System Settings › Keyboard, which is
// AppleKeyboardUIMode 2 in the global domain); AppKit ignores the setting passed as a launch argument.
import ApplicationServices
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("Usage: swift scripts/ax-audit.swift <ForeloopPilot.app> <probe dir>")
    exit(2)
}
guard AXIsProcessTrusted() else {
    print("This process needs Accessibility permission in System Settings › Privacy & Security.")
    exit(3)
}
let directory = URL(fileURLWithPath: arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let app = Process()
app.executableURL = URL(fileURLWithPath: arguments[1]).appendingPathComponent("Contents/MacOS/ForeloopPilot")
app.arguments = ["--probe-dir", directory.path, "--probe-accessibility"]
try app.run()
let root = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(root, 3)

func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
    var result: AnyObject?
    return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
}

func text(_ element: AXUIElement, _ attribute: String) -> String {
    let raw = value(element, attribute)
    return ((raw as? String) ?? (raw as? NSAttributedString)?.string ?? "").trimmingCharacters(in: .whitespaces)
}

func point(_ element: AXUIElement, _ attribute: String) -> CGPoint {
    var result = CGPoint.zero
    if let raw = value(element, attribute), CFGetTypeID(raw) == AXValueGetTypeID() {
        AXValueGetValue(raw as! AXValue, .cgPoint, &result)
    }
    return result
}

func size(_ element: AXUIElement) -> CGSize {
    var result = CGSize.zero
    if let raw = value(element, kAXSizeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() {
        AXValueGetValue(raw as! AXValue, .cgSize, &result)
    }
    return result
}

func parameterized(_ element: AXUIElement, _ attribute: String, _ parameter: AnyObject) -> AnyObject? {
    var result: AnyObject?
    return AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, parameter, &result) == .success
        ? result : nil
}

/// Whether VoiceOver can speak a text area, not just name it: an insertion point inside the text, and for the
/// first line with text, styled text to speak and bounds to draw its cursor on. A readable value alone is not
/// enough; on 7 Dec 2026 (#74) the terminal passed that check and VoiceOver still read nothing.
func speaks(_ element: AXUIElement) -> Bool {
    guard let count = value(element, kAXNumberOfCharactersAttribute) as? Int,
          let insertion = value(element, kAXInsertionPointLineNumberAttribute) as? Int,
          let rawSelected = value(element, kAXSelectedTextRangeAttribute),
          CFGetTypeID(rawSelected) == AXValueGetTypeID() else { return false }
    var selected = CFRange()
    AXValueGetValue(rawSelected as! AXValue, .cfRange, &selected)
    guard selected.location >= 0, selected.location <= count else { return false }
    for line in 0...max(0, insertion) {
        guard let rawRange = parameterized(element, kAXRangeForLineParameterizedAttribute, NSNumber(value: line)),
              CFGetTypeID(rawRange) == AXValueGetTypeID() else { return false }
        var range = CFRange()
        AXValueGetValue(rawRange as! AXValue, .cfRange, &range)
        if range.length == 0 { continue }
        guard let spoken = parameterized(element, kAXAttributedStringForRangeParameterizedAttribute, rawRange)
                as? NSAttributedString, !spoken.string.isEmpty,
              let rawBounds = parameterized(element, kAXBoundsForRangeParameterizedAttribute, rawRange),
              CFGetTypeID(rawBounds) == AXValueGetTypeID() else { return false }
        var bounds = CGRect.zero
        AXValueGetValue(rawBounds as! AXValue, .cgRect, &bounds)
        return bounds.width > 0 && bounds.height > 0
    }
    return count == 0
}

/// Roles VoiceOver announces as something to act on or look at, which need a name of their own.
let named: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXSlider",
                          "AXTextField", "AXLink", "AXDisclosureTriangle", "AXComboBox", "AXIncrementor",
                          "AXColorWell", "AXImage", "AXTextArea"]
var unnamed: [String: Set<String>] = [:]
var roles: [String: Int] = [:]
var total = 0
var textAreas = 0
var readableTextAreas = 0
var spokenTextAreas = 0
var step = 0
let files = FileManager.default
while app.isRunning {
    let ready = directory.appendingPathComponent("ax-ready-\(step)")
    guard let place = try? String(contentsOf: ready, encoding: .utf8) else {
        if files.fileExists(atPath: directory.appendingPathComponent("ax-finished").path) { break }
        usleep(50_000)
        continue
    }
    let windows = (value(root, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    var stack = windows.map { ($0, point($0, kAXPositionAttribute), 0) }
    while let (element, origin, depth) = stack.popLast() {
        total += 1
        let role = text(element, kAXRoleAttribute)
        roles[role, default: 0] += 1
        if role == "AXTextArea" {
            textAreas += 1
            if !text(element, kAXValueAttribute).isEmpty { readableTextAreas += 1 }
            if speaks(element) { spokenTextAreas += 1 }
        }
        if named.contains(role) {
            let names = [text(element, kAXTitleAttribute), text(element, kAXDescriptionAttribute),
                         text(element, kAXPlaceholderValueAttribute)]
            let subrole = text(element, kAXSubroleAttribute)
            // VoiceOver names the window's own buttons from their subrole ("close button"), and so the arrows and
            // page areas of AppKit's scroll bars, which appear whenever a list is longer than its sheet.
            let windowButton = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton",
                                "AXIncrementArrow", "AXDecrementArrow", "AXIncrementPage", "AXDecrementPage"]
                .contains(subrole)
            if !windowButton && names.allSatisfy(\.isEmpty) && value(element, kAXTitleUIElementAttribute) == nil {
                let help = text(element, kAXHelpAttribute)
                let at = point(element, kAXPositionAttribute)
                let extent = size(element)
                let place2 = help.isEmpty
                    ? "at \(Int(at.x - origin.x)),\(Int(at.y - origin.y)) size \(Int(extent.width))x\(Int(extent.height))"
                    : "with help \"\(help)\""
                unnamed["\(role)\(subrole.isEmpty ? "" : " " + subrole) \(place2)", default: []].insert(place)
            }
        }
        if depth < 80, let children = value(element, kAXChildrenAttribute) as? [AXUIElement] {
            stack += children.map { ($0, origin, depth + 1) }
        }
    }
    try "\(total)".write(to: directory.appendingPathComponent("ax-done-\(step)"), atomically: true, encoding: .utf8)
    step += 1
}

var lines = ["VoiceOver names: \(total) elements read from outside the app across \(step) states",
             "Terminal text areas: \(readableTextAreas) of \(textAreas) had readable text, "
                + "\(spokenTextAreas) could be spoken from the cursor",
             "Roles: " + roles.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")]
if textAreas == 0 || readableTextAreas < textAreas {
    lines.append("Unnamed terminal text: \(textAreas - readableTextAreas) of \(textAreas) text areas had no readable text")
}
if spokenTextAreas < textAreas {
    lines.append("Unspoken terminal text: \(textAreas - spokenTextAreas) of \(textAreas) text areas gave VoiceOver no "
                 + "styled text, bounds or insertion point to read from")
}
for (item, places) in unnamed.sorted(by: { $0.key < $1.key }) {
    lines.append("Unnamed \(item) in \(places.count) states: \(places.sorted().joined(separator: "; "))")
}
try lines.joined(separator: "\n").write(to: directory.appendingPathComponent("ax-findings.txt"),
                                         atomically: true, encoding: .utf8)

// Keyboard phase: at each focus stop the app announces, answer with the focused element's spoken name
// ("Layout, menu button") and photograph only the Foreloop window when asked.
var shot = 0
while app.isRunning {
    let ready = directory.appendingPathComponent("key-ready-\(shot)")
    guard let note = try? String(contentsOf: ready, encoding: .utf8) else { usleep(50_000); continue }
    let parts = note.split(separator: " ", maxSplits: 1).map(String.init)
    var spoken = ""
    if let raw = value(root, kAXFocusedUIElementAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() {
        let focused = raw as! AXUIElement
        let name = [kAXDescriptionAttribute, kAXTitleAttribute].map { text(focused, $0) }.first { !$0.isEmpty } ?? ""
        let kind = text(focused, kAXRoleDescriptionAttribute)
        spoken = name.isEmpty ? "" : name + (kind.isEmpty ? "" : ", " + kind)
    }
    if parts.count == 2, parts[1] != "-" {
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", parts[0], directory.appendingPathComponent(parts[1] + ".png").path]
        try? capture.run()
        capture.waitUntilExit()
    }
    try spoken.write(to: directory.appendingPathComponent("key-done-\(shot)"), atomically: true, encoding: .utf8)
    shot += 1
}
app.waitUntilExit()
print(lines.joined(separator: "\n"))
exit(app.terminationStatus)
