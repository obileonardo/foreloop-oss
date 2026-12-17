import AppKit
import ForeloopCore
import WebKit

extension TerminalInteractionProbe {
    /// Use the disposable server in scripts/probe-project-preview.py.
    func checkLivePreview(port: UInt16, controls: ProbeControls) async throws {
        guard let menu = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = menu.items.firstIndex(where: { $0.title == "Toggle Project Preview" }),
              let terminal = model.activeSpace.terminalState, let surface = terminal.surface else {
            throw Failure("Project Preview needs a working menu command and terminal")
        }
        menu.performActionForItem(at: item)
        guard let preview = model.projectPreview else { throw Failure("Preview did not open") }
        preview.address = "http://127.0.0.1:\(port)/"
        let start = ContinuousClock.now
        let delayed = ProcessInfo.processInfo.arguments.contains("--probe-delayed-preview")
        try await controls.press("Open local preview")
        if delayed {
            try await Task.sleep(for: .milliseconds(500))
            try require(preview.loading, "The fixture did not delay the first page")
            preview.snapshot()
            try require(!preview.capturing && preview.temporary.isEmpty, "Captured a loading page")
            try await Task.sleep(for: .seconds(3))
        }
        try await wait(for: "The local page failed to load") { !preview.loading }
        var timings = ["Navigation finished in \(start.duration(to: .now))"]
        guard let page = preview.page, preview.message == nil, page.url?.port == Int(port) else {
            throw Failure(preview.message ?? "Preview did not receive the local page")
        }
        let viewport = try await page.evaluateJavaScript("window.initialViewport") as? [Int]
        guard let viewport, viewport.count == 2, viewport.allSatisfy({ $0 > 0 }) else {
            throw Failure("Cold navigation started without a viewport")
        }
        timings.append("Initial viewport \(viewport[0]) x \(viewport[1])")
        for layout in [WorkspaceLayout.workstation, .roadster, .severance, .silo] {
            let wide = layout == .workstation || layout == .roadster
            model.selectLayout(layout)
            model.selectLook(layout == .workstation ? .paperStudio : .midnightGlass)
            window.setContentSize(wide ? NSSize(width: 1440, height: 900) : NSSize(width: 1024, height: 680))
            try await Task.sleep(for: .milliseconds(400))
            try require(page.window === window && page.bounds.width >= 290 && page.bounds.height >= 150,
                        "Preview lost its visible area")
            var painted = false
            for attempt in 1...5 {
                let image = try await ProbeWindowCapture.write(window, in: directory, as: "live-\(layout.rawValue)",
                                                               requireFullWindow: true)
                if hasPreviewContent(image, page: page) {
                    timings.append("\(layout.rawValue) painted on capture \(attempt) at \(start.duration(to: .now))")
                    painted = true
                    break
                }
                try await Task.sleep(for: .milliseconds(300))
            }
            try require(painted, "Blank \(layout.rawValue) preview")
        }
        try timings.joined(separator: "\n").write(to: directory.appendingPathComponent("preview-timing.txt"),
                                                atomically: true, encoding: .utf8)
        let changed = try await page.evaluateJavaScript("""
            document.querySelectorAll('button')[1].click();
            document.getElementById('all').hidden
            """) as? Bool
        try require(changed == true, "Could not change the local filter")
        try await controls.press("Capture")
        try await wait(for: "No temporary snapshot appeared") {
            preview.selected != nil && preview.checkpoints.count == 1
        }
        try require(preview.saved.isEmpty, "A capture was saved automatically")
        try await controls.press("Save on Mac")
        guard let save = model.confirmation else { throw Failure("Missing image privacy review") }
        model.answerConfirmation(save.id, allow: true)
        try await wait(for: "Image did not persist") {
            !preview.updating && preview.saved.count == 1 && preview.selection?.image != nil && preview.temporary.isEmpty
        }
        try await controls.press("Return to Live")
        let preserved = try await page.evaluateJavaScript("document.getElementById('all').hidden") as? Bool
        try require(preview.selected == nil && preserved == true, "Snapshot lost the live filter")
        let detail = URL(string: "http://127.0.0.1:\(port)/details.html")!
        _ = try await page.evaluateJavaScript("document.querySelector('a').click()")
        try await wait(for: "Cannot navigate to another local page") { page.url == detail && !preview.loading }
        try await controls.press("Back")
        try await wait(for: "Back did not restore the first page") { page.url?.path == "/" && !preview.loading }
        // Start a capture and reload the same URL before WebKit can return it.
        preview.snapshot()
        try require(preview.capturing, "The page was not ready to capture")
        preview.open()
        try require(!preview.capturing, "Reopening the same URL retained an old capture")
        try await wait(for: "Reopening did not finish") { !preview.loading && preview.message == nil }
        try require(preview.temporary.isEmpty && preview.selected == nil, "Stale capture replaced the live page")
        try await controls.press("Reload preview")
        try await wait(for: "Reload did not finish") { !preview.loading && preview.message == nil }
        preview.address = "file:///unavailable"
        try await controls.press("Open local preview")
        try require(preview.message != nil && page.url?.port == Int(port), "Invalid destination replaced the preview")
        try await controls.press("Close project preview")
        try require(model.projectPreview == nil && model.activeSpace.terminalState?.surface === surface,
                    "Leaving the preview replaced the terminal")
        model.selectLayout(.workstation)
        window.setContentSize(NSSize(width: 1440, height: 900))
        try await Task.sleep(for: .milliseconds(450))
        menu.performActionForItem(at: item)
        guard let recovered = model.projectPreview else { throw Failure("Cannot reopen preview") }
        try await wait(for: "Missing offline snapshot") { !recovered.updating && recovered.saved.count == 1 }
        try require(recovered.page == nil && recovered.address.isEmpty && recovered.saved.first?.image != nil,
                    "Offline recovery navigated or lost the image")
        try await controls.press("Open latest")
        try require(recovered.selection?.image != nil && recovered.page == nil, "Open latest lost the offline image")
        try await Task.sleep(for: .milliseconds(350))
        _ = try await ProbeWindowCapture.write(window, in: directory, as: "offline-preview", requireFullWindow: true)
        try await controls.press("Remove saved snapshot")
        guard let cancel = model.confirmation else { throw Failure("Missing removal review") }
        try await wait(for: "The removal question did not open") { ModalRegistry.frame(in: window) != nil }
        model.answerConfirmation(cancel.id, allow: false)
        try await wait(for: "Cancel left the removal question open") { ModalRegistry.frame(in: window) == nil }
        try require(recovered.saved.count == 1, "Cancel removed a saved image")
        try await controls.press("Remove saved snapshot")
        guard let remove = model.confirmation else { throw Failure("Missing second removal review") }
        model.answerConfirmation(remove.id, allow: true)
        try await wait(for: "Could not remove saved image") { !recovered.updating && recovered.saved.isEmpty }
        try await controls.press("Close project preview")
        try "Saved and recovered an image offline, cancelled removal, then removed it. Four layouts painted the local page. A filter survived capture and return. Followed a link, went back, reloaded, rejected an invalid scheme and closed with the same terminal.\n"
            .write(to: directory.appendingPathComponent("preview-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Sample inside the page, excluding toolbars, dividers and the terminal. The
    /// local fixture has dark type on paper. didFinish alone can precede paint.
    private func hasPreviewContent(_ image: NSBitmapImageRep, page: WKWebView) -> Bool {
        let frame = page.convert(page.bounds, to: nil).insetBy(dx: 12, dy: 12)
        let scale = CGFloat(image.pixelsWide) / window.frame.width
        var ink = 0
        var paper = 0
        for y in stride(from: frame.maxY, through: frame.minY, by: -3) {
            let row = image.pixelsHigh - 1 - Int(y * scale)
            for x in stride(from: frame.minX, through: frame.maxX, by: 3) {
                let column = Int(x * scale)
                guard (0..<image.pixelsWide).contains(column), (0..<image.pixelsHigh).contains(row),
                      let value = image.colorAt(x: column, y: row)?.usingColorSpace(.deviceGray)?.whiteComponent
                else { continue }
                if value < 0.48 { ink += 1 }
                if value > 0.9 { paper += 1 }
                if ink >= 80 && paper >= 500 { return true }
            }
        }
        return false
    }
}
