import AppKit
import Carbon.HIToolbox
import CoreImage
import ForeloopCore
import GhosttyTerminal
import UniformTypeIdentifiers

@MainActor
final class ForeloopTerminalView: AppTerminalView {
    var clipboard: () -> NSPasteboard = { .general }
    /// Sends Control-V so an agent CLI reads a pasted picture from the clipboard itself. Nil where no agent reads one.
    var onAgentImagePaste: (() -> Bool)?
    var onResponderChange: ((Bool) -> Void)?
    var readSelectedText: (() -> String?)?
    var copyOnSelection: () -> Bool = { false }
    var quoteOnSelection: () -> Bool = { true }
    var selectionActions: PaneSelection?
    var supportsQuotes = false
    private var selectionStart: CGPoint?
    var selectedLink: (() -> TerminalLink?)?
    var openLink: ((TerminalLink) -> Void)?
    var onSpaceSwipe: ((Int) -> Void)?
    /// Fired when the person submits a typed or pasted line with unmodified Return, so Severance can
    /// drop prompt blocks into the active MDR bin across every agent Space.
    var onPromptSubmit: (() -> Void)?
    /// Return without any typing since the last one: an accepted choice, an empty line or a recalled request.
    var onUntypedReturn: (() -> Void)?
    var onPromptDraft: (() -> Void)?
    private var hasBufferedInput = false {
        didSet { if hasBufferedInput && !oldValue { onPromptDraft?() } }
    }
    /// What VoiceOver calls this terminal, such as "Shell terminal".
    var accessibilityName = "Terminal"
    /// The visible screen, row by row, read from Ghostty when VoiceOver asks, so it is never stale.
    var screenRows: (() -> TerminalScreenRead?)?
    /// A phosphor glow around the text, drawn by Core Animation from the text's own pixels while the terminal's
    /// background is clear: the Severance screen. Nil draws none.
    var phosphorGlow: NSColor? {
        didSet { applyPhosphorGlow() }
    }
    /// The glow's spread and strength. A layer's shadow spreads a thin stroke's light more thinly the wider it gets, so
    /// a stronger glow is a brighter colour at full opacity, not a wider one (#94).
    var phosphorRadius: CGFloat = 3 {
        didSet { applyPhosphorGlow() }
    }
    var phosphorOpacity: Float = 0.9 {
        didSet { applyPhosphorGlow() }
    }
    /// Harmonises stray blue-dominant 24-bit true-colour terminal cells (such as Severance-cached OSC 11 composer
    /// boxes or hardcoded cobalt CLI accents) into Silo's emerald-mint phosphor gamut via a cached 3D LUT (D-066).
    var harmonizesBlueToSiloPhosphor = false {
        didSet {
            guard harmonizesBlueToSiloPhosphor != oldValue else { return }
            applyPhosphorGlow()
        }
    }
    var surfaceAgent: AgentSurface?
    var agentLaunchGround: String?
    private var previousCodexGrounds: [String] = []

    func updateAgentColors(layout: WorkspaceLayout, look: WorkspaceLook) {
        guard let surfaceAgent, let launch = agentLaunchGround else { return }
        let ground = AgentSurfaceTones.ground(layout: layout, look: look)
        if previousCodexGrounds.last != ground {
            previousCodexGrounds.removeAll { $0 == ground }
            previousCodexGrounds.append(ground)
            if previousCodexGrounds.count > 6 { previousCodexGrounds.removeFirst() }
        }
        agentHighlightColors = AgentHighlightColors(agent: surfaceAgent, layout: layout, look: look, grounds: [launch] + previousCodexGrounds)
    }

    var agentCellGrid: (() -> SIMD4<Int32>?)?
    private var agentFilter: AgentHighlightFilter?
    var agentHighlightColors: AgentHighlightColors? {
        didSet { if oldValue != agentHighlightColors { applyPhosphorGlow() } }
    }

    /// Whether this terminal takes drops. Every Space's terminal stays mounted, stacked in one place, and AppKit
    /// gives a drop to the topmost view registered for it whatever SwiftUI shows, so a terminal out of sight
    /// unregisters and the drop reaches the one on screen.
    var acceptsDrops = true {
        didSet {
            guard acceptsDrops != oldValue else { return }
            if acceptsDrops { registerForDraggedTypes(dropTypes) } else { unregisterDraggedTypes() }
        }
    }

    /// The engine's drop types and file promises: a screenshot or screen recording thumbnail, or a file dragged out
    /// of an app, may offer its file only as a promise.
    private var dropTypes: [NSPasteboard.PasteboardType] = []
    private var observesDisplayOptions = false
    private static let promiseQueue = OperationQueue()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        dropTypes = registeredDraggedTypes + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        registerForDraggedTypes(dropTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Increase Contrast turns the glow off at once, as it does the screen's other glows.
        if window != nil {
            if !observesDisplayOptions {
                observesDisplayOptions = true
                NSWorkspace.shared.notificationCenter.addObserver(
                    self, selector: #selector(displayOptionsChanged(_:)),
                    name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
            }
            applyPhosphorGlow()
        } else {
            if observesDisplayOptions {
                observesDisplayOptions = false
                NSWorkspace.shared.notificationCenter.removeObserver(
                    self, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
            }
            agentFilter?.detach()
            agentFilter = nil
        }
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func displayOptionsChanged(_ notification: Notification) {
        applyPhosphorGlow()
    }

    /// The renderer can swap the backing layer for an IOSurface layer, so the glow is checked again on layout.
    override func layout() {
        super.layout()
        applyPhosphorGlow()
    }

    /// Increase Contrast and Reduce Transparency turn the glow off, so every glyph keeps a sharp edge.
    /// Silo's blue-to-phosphor harmoniser stays active whenever enabled so stray true-colour blue cells never bleed
    /// into Silo's emerald CRT glass.
    private func applyPhosphorGlow() {
        guard let layer else { return }
        let workspace = NSWorkspace.shared
        let glow = workspace.accessibilityDisplayShouldIncreaseContrast || workspace.accessibilityDisplayShouldReduceTransparency
            || phosphorOpacity <= 0 ? nil : phosphorGlow
        let opacity: Float = glow == nil ? 0 : min(1, phosphorOpacity)
        let radius: CGFloat = glow == nil ? 0 : phosphorRadius
        if layer.shadowColor != glow?.cgColor || layer.shadowOpacity != opacity || layer.shadowRadius != radius {
            layer.shadowColor = glow?.cgColor
            layer.shadowOpacity = opacity
            layer.shadowRadius = radius
            layer.shadowOffset = .zero
        }
        applySiloColorFilter(to: layer)
        if let colors = agentHighlightColors, let grid = agentCellGrid, window != nil {
            if let agentFilter, agentFilter.isAttached(to: layer) {
                agentFilter.update(colors)
            } else {
                agentFilter?.detach()
                agentFilter = AgentHighlightFilter(host: layer, colors: colors, grid: grid)
            }
        } else {
            agentFilter?.detach()
            agentFilter = nil
        }
    }

    private static let siloFilterName = "ForeloopSiloPhosphorHarmonizer"
    private var enabledCoreImageForSilo = false

    private func applySiloColorFilter(to layer: CALayer) {
        let filters = layer.filters ?? []
        let siloIndex = filters.firstIndex { ($0 as? CIFilter)?.name == Self.siloFilterName }
        if harmonizesBlueToSiloPhosphor {
            guard siloIndex == nil, let filter = Self.makeSiloPhosphorHarmonizer() else { return }
            if !layerUsesCoreImageFilters {
                layerUsesCoreImageFilters = true
                enabledCoreImageForSilo = true
            }
            layer.filters = filters + [filter]
        } else {
            if let siloIndex {
                var remaining = filters
                remaining.remove(at: siloIndex)
                layer.filters = remaining.isEmpty ? nil : remaining
            }
            if enabledCoreImageForSilo {
                enabledCoreImageForSilo = false
                if layer.filters?.isEmpty != false { layerUsesCoreImageFilters = false }
            }
        }
    }

    private static let siloPhosphorCubeDimension = 32
    private static let siloPhosphorCubeData: Data = {
        let size = siloPhosphorCubeDimension
        var floats = [Float]()
        floats.reserveCapacity(size * size * size * 4)
        let denom = Double(size - 1)
        for bi in 0..<size {
            let b = Double(bi) / denom
            for gi in 0..<size {
                let g = Double(gi) / denom
                for ri in 0..<size {
                    let r = Double(ri) / denom
                    let mapped = SiloPalette.harmonizePhosphorRGB(r: r, g: g, b: b)
                    floats.append(Float(mapped.r))
                    floats.append(Float(mapped.g))
                    floats.append(Float(mapped.b))
                    floats.append(1.0)
                }
            }
        }
        return floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }()

    private static func makeSiloPhosphorHarmonizer() -> CIFilter? {
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return nil }
        filter.setValue(siloPhosphorCubeDimension, forKey: "inputCubeDimension")
        filter.setValue(siloPhosphorCubeData, forKey: "inputCubeData")
        filter.setValue(CGColorSpace(name: CGColorSpace.sRGB), forKey: "inputColorSpace")
        filter.name = siloFilterName
        return filter
    }

    override func keyDown(with event: NSEvent) {
        if window?.firstResponder === self {
            selectionActions?.dismissReceipt()
            let modifiers = event.modifierFlags.intersection([.shift, .control, .option, .command])
            if event.keyCode == kVK_Escape || (modifiers == .control && event.keyCode == kVK_ANSI_C) {
                hasBufferedInput = false
            } else if (event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter), modifiers.isEmpty {
                if hasBufferedInput {
                    hasBufferedInput = false
                    onPromptSubmit?()
                } else { onUntypedReturn?() }
            } else if modifiers.intersection([.command, .control]).isEmpty,
                      let chars = event.characters,
                      chars.unicodeScalars.contains(where: {
                          // AppKit encodes arrows and function keys in this private-use range.
                          $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value)
                      }) {
                hasBufferedInput = true
            }
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        if !handleHostPaste(from: clipboard()) { super.paste(sender) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.type == .keyDown, event.keyCode == kVK_ANSI_R,
           event.modifierFlags.intersection([.command, .shift, .option, .control]) == [.command, .shift],
           supportsQuotes, let selectionActions, let text = readSelectedText?(), TerminalQuote(text) != nil {
            selectionActions.begin(text)
            return true
        }
        // The terminal takes Tab as shell input, so Control-Tab leaves it, as it leaves any AppKit text view.
        if window?.firstResponder === self, event.type == .keyDown, event.keyCode == kVK_Tab,
           event.modifierFlags.intersection([.command, .option, .control]) == .control {
            if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
            return true
        }
        if window?.firstResponder === self, event.type == .keyDown, event.keyCode == kVK_ANSI_V,
           event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           handleHostPaste(from: clipboard()) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dragOperation(for: sender.draggingPasteboard) ?? super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dragOperation(for: sender.draggingPasteboard) ?? super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard acceptsDrops else { return false }
        let board = sender.draggingPasteboard
        if acceptsFileDrops {
            let files = droppedFiles(in: board)
            let promises = filePromises(in: board)
            let staging = TerminalFileStaging.directory
            let temporary = files.filter { DropStaging.needsStaging($0.path, stagingDirectory: staging.path) }
            // A thumbnail's own file sits in a folder the shell may not be able to read; its promise writes a copy
            // into ours instead.
            if !promises.isEmpty, temporary.count == files.count {
                receive(promises, into: staging)
                return true
            }
            if !temporary.isEmpty {
                TerminalFileStaging.removeStaleFiles()
                if let copies = try? DropStaging.stage(temporary, in: staging) {
                    let staged = Dictionary(zip(temporary, copies), uniquingKeysWith: { first, _ in first })
                    return pasteWithProtection(text: DropStaging.pasteText(for: files.map { staged[$0] ?? $0 }))
                }
            }
        }
        return super.performDragOperation(sender)
    }

    /// Nil leaves the decision to the engine: only a drop that offers nothing but file promises is decided here.
    private func dragOperation(for board: NSPasteboard) -> NSDragOperation? {
        guard acceptsDrops else { return [] }
        guard acceptsFileDrops, droppedFiles(in: board).isEmpty, !filePromises(in: board).isEmpty else { return nil }
        return .copy
    }

    private func droppedFiles(in board: NSPasteboard) -> [URL] {
        (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    private func filePromises(in board: NSPasteboard) -> [NSFilePromiseReceiver] {
        (board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]) ?? []
    }

    /// Has each promised file written into a new drop folder and pastes its path as it arrives, the paths of one
    /// drop separated by spaces.
    private func receive(_ promises: [NSFilePromiseReceiver], into staging: URL) {
        TerminalFileStaging.removeStaleFiles()
        guard let folder = try? DropStaging.makeDropFolder(in: staging) else { return }
        let arrivals = PromiseArrivals()
        for promise in promises {
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: Self.promiseQueue) { [weak self] file, error in
                guard error == nil else { return }
                Task { @MainActor in
                    guard let self else { return }
                    let separator = arrivals.count == 0 ? "" : " "
                    arrivals.count += 1
                    _ = self.pasteWithProtection(text: separator + DropStaging.pasteText(for: [file]))
                }
            }
        }
    }

    @MainActor private final class PromiseArrivals {
        var count = 0
    }

    override var acceptsFirstResponder: Bool {
        if let window, ModalRegistry.isShowing(in: window) { return false }
        return super.acceptsFirstResponder
    }

    override func becomeFirstResponder() -> Bool {
        if let window, ModalRegistry.isShowing(in: window) { return false }
        let accepted = super.becomeFirstResponder()
        if accepted { onResponderChange?(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { onResponderChange?(false) }
        return accepted
    }

    override func swipe(with event: NSEvent) {
        if !isMouseCaptured, abs(event.deltaX) > abs(event.deltaY), let onSpaceSwipe {
            onSpaceSwipe(event.deltaX > 0 ? -1 : 1)
        } else {
            super.swipe(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        selectionActions?.dismissReceipt()
        selectionStart = event.locationInWindow
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        defer { selectionStart = nil }
        let point = convert(event.locationInWindow, from: nil)
        // Leave clicks and drags owned by a terminal app alone. A failed drag is
        // the useful moment to explain the terminal's local selection modifier.
        if supportsQuotes, quoteOnSelection(), isMouseCaptured, !event.modifierFlags.contains(.shift),
           let start = selectionStart,
           hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 6,
           selectionRegion == nil {
            selectionActions?.explainMouseCapture()
            return
        }
        completedSelection(at: CGPoint(x: point.x, y: bounds.height - point.y))
    }

    override func selectAll(_ sender: Any?) {
        super.selectAll(sender)
        completedSelection()
    }

    private(set) var insertingQuote = false

    func insertQuote(_ text: String) -> Bool {
        guard supportsQuotes else { return false }
        insertingQuote = true
        defer { insertingQuote = false }
        guard pasteWithProtection(text: text), selectionActions?.blocked != true else { return false }
        hasBufferedInput = true
        return true
    }

    func completedSelection(at point: CGPoint? = nil) {
        guard let text = readSelectedText?(), !text.isEmpty else {
            selectionActions?.dismissReceipt()
            return
        }
        var copied = false
        if copyOnSelection() {
            let board = clipboard()
            board.clearContents()
            copied = board.setString(text, forType: .string)
        }
        selectionActions?.show(text, copied: copied, canQuote: supportsQuotes && quoteOnSelection(), anchor: point)
    }

    @objc private func quoteSelection() {
        guard supportsQuotes, let text = readSelectedText?() else { return }
        selectionActions?.begin(text)
    }

    // Ghostty opens this menu directly on rightMouseUp, bypassing menu(for:).
    override func selectionContextMenu() -> NSMenu {
        let menu = super.selectionContextMenu()
        if supportsQuotes, let text = readSelectedText?(), TerminalQuote(text) != nil {
            let quote = NSMenuItem(title: InterfaceLanguage.text("Quote Reply"), action: #selector(quoteSelection), keyEquivalent: "r")
            quote.keyEquivalentModifierMask = [.shift, .command]
            quote.target = self
            menu.addItem(quote)
        }
        guard let link = selectedLink?() else { return menu }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let title = if case .file = link { "Reveal in Finder" } else { "Open Link" }
        let item = NSMenuItem(title: title, action: #selector(openSelection(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = link
        menu.addItem(item)
        return menu
    }

    @objc private func openSelection(_ item: NSMenuItem) {
        if let link = item.representedObject as? TerminalLink { openLink?(link) }
    }

    // MARK: VoiceOver

    // The terminal is a read-only text area to VoiceOver, one line per screen row. Its insertion point is the
    // terminal's cursor, so VoiceOver reads from where typing goes, and every range has a place on screen, so
    // VoiceOver's cursor sits on the text it reads. VoiceOver speaks a text area from its attributed string,
    // and finds its place from the bounds of a range: without both it names the terminal and reads nothing.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    override func accessibilityLabel() -> String? { accessibilityName }
    override func accessibilityValue() -> Any? { screen.text.text }
    override func accessibilityNumberOfCharacters() -> Int { screen.text.length }
    override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: screen.text.length) }
    override func accessibilitySelectedTextRange() -> NSRange { NSRange(location: screen.text.insertionPoint, length: 0) }
    override func accessibilitySelectedText() -> String? { "" }
    override func accessibilityInsertionPointLineNumber() -> Int { screen.text.insertionLine }
    override func accessibilityString(for range: NSRange) -> String? { screen.text.string(for: range) }
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        screen.text.string(for: range).map { NSAttributedString(string: $0) }
    }
    override func accessibilityLine(for index: Int) -> Int { screen.text.line(for: index) }
    override func accessibilityRange(forLine line: Int) -> NSRange { screen.text.range(forLine: line) }
    override func accessibilityRange(for index: Int) -> NSRange {
        let text = screen.text.text as NSString
        guard index >= 0, index < text.length else { return NSRange(location: min(max(0, index), text.length), length: 0) }
        return text.rangeOfComposedCharacterSequence(at: index)
    }
    override func accessibilityStyleRange(for index: Int) -> NSRange { NSRange(location: 0, length: screen.text.length) }
    override func accessibilityRange(for point: NSPoint) -> NSRange {
        let current = screen
        guard let grid = current.grid, let window else { return NSRange(location: current.text.insertionPoint, length: 0) }
        let local = convert(window.convertPoint(fromScreen: point), from: nil)
        let row = Int(((bounds.height - local.y - grid.top) / grid.cell.height).rounded(.down))
        let column = Int(((local.x - grid.left) / grid.cell.width).rounded(.down))
        return accessibilityRange(for: current.text.index(atRow: row, column: max(0, column)))
    }
    override func accessibilityFrame(for range: NSRange) -> NSRect {
        let current = screen
        guard let grid = current.grid else { return .zero }
        let rect = current.text.cells(for: range).reduce(NSRect.null) { frame, cells in
            frame.union(NSRect(x: grid.left + CGFloat(cells.columns.lowerBound) * grid.cell.width,
                               y: bounds.height - grid.top - CGFloat(cells.row + 1) * grid.cell.height,
                               width: CGFloat(cells.columns.count) * grid.cell.width,
                               height: grid.cell.height))
        }
        guard !rect.isNull, let window else { return .zero }
        return window.convertToScreen(convert(rect, to: nil))
    }

    /// Where the grid sits, in view points from the top left, and its cell size.
    private struct ScreenGrid {
        var left: CGFloat
        var top: CGFloat
        var cell: CGSize
    }

    /// One read of the screen, kept for a moment: VoiceOver asks a burst of questions about the same text and
    /// every answer must agree.
    private var screen: (text: TerminalScreenText, grid: ScreenGrid?) {
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = screenCache, now - cached.time < 0.25 { return (cached.text, cached.grid) }
        guard let read = screenRows?(), !read.rows.isEmpty else {
            return (TerminalScreenText(rows: [], cursor: nil), nil)
        }
        var grid: ScreenGrid?
        var cursor: (row: Int, column: Int)?
        if read.cellSize.width > 0, read.cellSize.height > 0 {
            // The engine gives the first cell's baseline; the cursor rectangle gives a cell's bottom edge, which
            // lies below its row's baseline by less than a cell, so the two together fix the rows' tops.
            var top = read.firstCell.y - read.cellSize.height * 0.8
            if let window {
                let caret = convert(window.convertFromScreen(firstRect(forCharacterRange: NSRange(location: 0, length: 0),
                                                                       actualRange: nil)), from: nil)
                let bottom = bounds.height - caret.minY
                let row = Int(((bottom - read.firstCell.y) / read.cellSize.height).rounded(.down))
                let column = Int(((caret.minX - read.firstCell.x) / read.cellSize.width).rounded(.down))
                if read.rows.indices.contains(row), column >= 0 {
                    cursor = (row, column)
                    top = bottom - CGFloat(row + 1) * read.cellSize.height
                }
            }
            grid = ScreenGrid(left: read.firstCell.x, top: top, cell: read.cellSize)
        }
        let text = TerminalScreenText(rows: read.rows, cursor: cursor)
        screenCache = (now, text, grid)
        return (text, grid)
    }
    private var screenCache: (time: TimeInterval, text: TerminalScreenText, grid: ScreenGrid?)?

    // MARK: Paste

    /// Pastes everything on the pasteboard, item by item in order (#86): text as text, files as their paths, and a
    /// picture with no file as a staged copy's path, or through the agent's own image paste when it is the only thing
    /// there. Every piece goes through the engine's protected paste, so bracketed paste and Confirm Paste still apply.
    private func handleHostPaste(from board: NSPasteboard) -> Bool {
        // Both the Edit menu and the terminal's Command-V path enter here.
        selectionActions?.dismissReceipt()
        let items = board.pasteboardItems ?? []
        let parts = PastePlan.parts(for: Self.planItems(items, on: board))
        // Nothing Foreloop can read: the engine tries the general pasteboard its own way. A private one has no more.
        guard !parts.isEmpty else { return board.name != .general }
        if PastePlan.isSingleImage(parts), let onAgentImagePaste {
            let accepted = onAgentImagePaste()
            if accepted { hasBufferedInput = true }
            return accepted || board.name != .general
        }
        let pieces = parts.compactMap { part -> String? in
            switch part {
            case let .text(text): text
            case let .file(url): DropStaging.shellEscaped(url.path)
            // Only where an agent reads pictures; the Shell has nothing to do with one.
            case let .image(index, type):
                onAgentImagePaste == nil ? nil : stagePicture(items[index], type: type).map { DropStaging.shellEscaped($0.path) }
            }
        }
        paste(pieces: PastePlan.pastes(pieces))
        return true
    }

    /// The pieces still to send behind the one being sent. If that one waits for approval, the approval takes these
    /// (``takePiecesAfterApproval()``) and sends them once allowed, so a paste in several pieces lands in order.
    private var piecesBehind: [String]?

    /// Sends `pieces` as separate protected pastes, in order, stopping at one that waits for approval.
    private func paste(pieces: [String]) {
        var remaining = pieces[...]
        while let piece = remaining.popFirst() {
            piecesBehind = Array(remaining)
            let accepted = pasteWithProtection(text: piece)
            // The engine asks for approval before the paste returns; the question took the rest with it.
            guard piecesBehind != nil else { return }
            piecesBehind = nil
            if accepted && !piece.isEmpty { hasBufferedInput = true }
        }
    }

    /// The pieces of the same paste behind the one that now waits for approval, for the approval to send.
    func takePiecesAfterApproval() -> [String]? {
        defer { piecesBehind = nil }
        return piecesBehind
    }

    /// Only a paste accepted by the user counts as input, even when it was the last piece.
    func resumeApprovedPaste(followedBy remaining: [String]) {
        hasBufferedInput = true
        paste(pieces: remaining)
    }

    /// Writes a pasted picture into the staging folder, as a type the agent CLIs open (PNG unless it already is a
    /// JPEG, GIF or WebP), and returns the copy.
    private func stagePicture(_ item: NSPasteboardItem, type: String) -> URL? {
        let direct: [UTType] = [.png, .jpeg, .gif, .webP]
        var picture: (data: Data, extension: String)?
        for format in direct where item.types.contains(NSPasteboard.PasteboardType(format.identifier)) {
            if let data = item.data(forType: NSPasteboard.PasteboardType(format.identifier)) {
                picture = (data, format.preferredFilenameExtension ?? "png")
                break
            }
        }
        if picture == nil, let data = item.data(forType: NSPasteboard.PasteboardType(type)),
           let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) {
            picture = (png, "png")
        }
        guard let picture else { return nil }
        TerminalFileStaging.removeStaleFiles()
        return try? DropStaging.stage(picture.data, named: "pasted-image.\(picture.extension)", in: TerminalFileStaging.directory)
    }

    private static let formattedTextTypes: Set<NSPasteboard.PasteboardType> = [
        .rtf, .rtfd, .html, NSPasteboard.PasteboardType("com.apple.webarchive"),
    ]
    private static let preferredImageTypes: [NSPasteboard.PasteboardType] = [UTType.png, .jpeg, .gif, .webP, .tiff]
        .map { NSPasteboard.PasteboardType($0.identifier) }

    /// What each item offers a paste. The older file-list type can hold several files on one item.
    private static func planItems(_ items: [NSPasteboardItem], on board: NSPasteboard) -> [PastePlan.Item] {
        var planned = items.map { item -> PastePlan.Item in
            var files: [URL] = []
            var link: URL?
            // A file reference URL (file:///.file/id=...) resolves to the file's path.
            func file(_ url: URL) -> URL { (url as NSURL).filePathURL ?? url }
            if let value = item.string(forType: .fileURL), let url = URL(string: value), url.isFileURL { files.append(file(url)) }
            if let value = item.string(forType: .URL), let url = URL(string: value) {
                if !url.isFileURL { link = url } else if files.isEmpty { files.append(file(url)) }
            }
            let images = item.types.filter { UTType($0.rawValue)?.conforms(to: .image) == true }
            let imageType = preferredImageTypes.first(where: images.contains) ?? images.first
            return PastePlan.Item(text: item.string(forType: .string), files: files, link: link,
                                  imageType: imageType?.rawValue,
                                  hasFormattedText: item.types.contains(where: formattedTextTypes.contains))
        }
        if !planned.contains(where: { !$0.files.isEmpty }),
           let paths = board.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String],
           !paths.isEmpty {
            if planned.isEmpty { planned = [PastePlan.Item()] }
            planned[0].files = paths.map { URL(fileURLWithPath: $0) }
        }
        return planned
    }
}

/// One read of a terminal's visible screen for VoiceOver.
struct TerminalScreenRead {
    /// Each screen row's text, from the top.
    var rows: [String]
    /// The first cell's left edge and text baseline, in view points from the top left, padding included.
    var firstCell: CGPoint
    var cellSize: CGSize
}
