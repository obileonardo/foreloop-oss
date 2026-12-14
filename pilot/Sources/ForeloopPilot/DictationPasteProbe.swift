import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal

/// Builds the pasteboards a dictation app could leave (its words with screenshots as files, in one item or several, a
/// picture with no file of its own, a Finder copy) on a private pasteboard, never the general one, pastes each into
/// fixture programs that record their input, and checks what arrives and in what order (#86). No agent CLI runs.
@MainActor
struct DictationPasteProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    private struct Fixture {
        let id: String
        let view: ForeloopTerminalView
        let output: URL
    }

    private static let start = "\u{1B}[200~", end = "\u{1B}[201~"
    private static let words = "Look at these two screenshots and tell me what changed."

    func run() async throws {
        let scratch = directory.appendingPathComponent("dictation-paste-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let reader = scratch.appendingPathComponent("record-input.py")
        // Records every byte of its terminal input. "bracketed" turns on bracketed paste first, as an agent CLI does.
        try """
        import os, pathlib, select, sys, termios, tty

        ready, received, mode = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
        fd = sys.stdin.fileno()
        original = termios.tcgetattr(fd)
        try:
            tty.setraw(fd)
            if mode == "bracketed":
                os.write(sys.stdout.fileno(), b"\\x1b[?2004h")
            ready.touch()
            with received.open("ab") as out:
                while select.select([fd], [], [], 120)[0]:
                    chunk = os.read(fd, 4096)
                    if not chunk:
                        break
                    out.write(chunk)
                    out.flush()
        finally:
            termios.tcsetattr(fd, termios.TCSANOW, original)
        """.write(to: reader, atomically: true, encoding: .utf8)

        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let png = bitmap.representation(using: .png, properties: [:]), let tiff = bitmap.tiffRepresentation else {
            throw Failure("Could not make the fixture picture")
        }
        let shots = scratch.appendingPathComponent("Aqua Voice/screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        let first = shots.appendingPathComponent("Screenshot 2026-12-07 at 10.00.01.png")
        let second = shots.appendingPathComponent("Screenshot 2026-12-07 at 10.00.02.png")
        try png.write(to: first)
        try png.write(to: second)
        let p1 = DropStaging.shellEscaped(first.path), p2 = DropStaging.shellEscaped(second.path)

        let bracketed = try await startFixture("claude", mode: "bracketed", reader: reader, in: scratch)
        let plain = try await startFixture("codex", mode: "plain", reader: reader, in: scratch)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        bracketed.view.clipboard = { board }
        plain.view.clipboard = { board }
        var report: [String] = []
        let words = Self.words

        func check(_ name: String, _ received: Data, _ expected: [String]) throws {
            let (pastes, outside) = Self.pastes(in: received)
            guard pastes.map(Self.normalized) == expected.map(Self.normalized), outside.isEmpty else {
                throw Failure("\(name): expected pastes \(expected), got \(pastes) with \(outside.debugDescription) outside")
            }
            report.append("\(name): \(pastes.count) paste\(pastes.count == 1 ? "" : "s"), in order.")
        }

        // Text only.
        model.selectSpace(id: bracketed.id)
        try check("Text only", try await paste(into: bracketed) { board.setString(words, forType: .string) }, [words])

        // Files only, as a writer of file URLs leaves them: one item each.
        try check("Two files", try await paste(into: bracketed) { board.writeObjects([first as NSURL, second as NSURL]) },
                  [p1, " ", p2])

        // A Finder copy: each item carries its file, its name as text and its icon.
        try check("Finder copy of two files", try await paste(into: bracketed) {
            board.writeObjects([first, second].map { file in
                let item = NSPasteboardItem()
                item.setString(file.absoluteString, forType: .fileURL)
                item.setString(file.lastPathComponent, forType: .string)
                item.setData(tiff, forType: .tiff)
                return item
            })
        }, [p1, " ", p2])

        // Words with two screenshot files on one item, through the older file-list type.
        let fileList = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        var listShape = ""
        try check("Words with two files on one item (file list)", try await paste(into: bracketed) {
            board.declareTypes([.string, fileList], owner: nil)
            board.setString(words, forType: .string)
            board.setPropertyList([first.path, second.path], forType: fileList)
            let items = board.pasteboardItems ?? []
            listShape = "\(items.count) item(s), the first with \(items.first?.types.count ?? 0) types"
        }, [words, " ", p1, " ", p2])
        report.append("  The file-list pasteboard reads back as \(listShape).")

        // Words and a file on one modern item, the second file on its own item.
        try check("Words and a file on one item, a second file after", try await paste(into: bracketed) {
            let item = NSPasteboardItem()
            item.setString(words, forType: .string)
            item.setString(first.absoluteString, forType: .fileURL)
            let other = NSPasteboardItem()
            other.setString(second.absoluteString, forType: .fileURL)
            board.writeObjects([item, other])
        }, [words, " ", p1, " ", p2])

        // Words and files as separate items, pasted with Command-V.
        try check("Words and files as separate items, Command-V", try await paste(into: bracketed, commandV: true) {
            let text = NSPasteboardItem()
            text.setString(words, forType: .string)
            board.writeObjects([text, first as NSURL, second as NSURL])
        }, [words, " ", p1, " ", p2])

        // A picture with no file and words on the same item: the words first, then the picture as a staged file.
        let together = try await paste(into: bracketed) {
            let item = NSPasteboardItem()
            item.setString(words, forType: .string)
            item.setData(png, forType: .png)
            board.writeObjects([item])
        }
        let stagedTogether = try staged(in: together, matching: png)
        try check("Words and a picture on one item", together, [words, " ", stagedTogether])

        // A picture item before a words item keeps that order.
        let apart = try await paste(into: bracketed) {
            let picture = NSPasteboardItem()
            picture.setData(tiff, forType: .tiff)
            let text = NSPasteboardItem()
            text.setString(words, forType: .string)
            board.writeObjects([picture, text])
        }
        let stagedApart = try staged(in: apart, matching: nil)
        try check("A picture then words as separate items", apart, [stagedApart, " ", words])
        report.append("  Each picture was staged under Foreloop's staging folder as a PNG, and the words came with it.")

        // A picture alone still goes to the agent's own image paste, and the clipboard is left as it was.
        var changeCount = 0
        let alone = try await paste(into: bracketed) {
            board.setData(png, forType: .png)
            changeCount = board.changeCount
        }
        guard alone == Data([0x16]), board.changeCount == changeCount else {
            throw Failure("A picture alone did not send exactly one Control-V: \(Array(alone))")
        }
        report.append("A picture alone: one Control-V for the agent to read it, and the clipboard unchanged.")

        // Several lines into a program with bracketed paste on go straight in, framed, with no question.
        let lines = "First line of the dictation.\nSecond line, with sudo in it."
        try check("Several lines into a bracketed-paste program", try await paste(into: bracketed) {
            board.setString(lines, forType: .string)
        }, [lines])
        try require(model.pendingPastePrompt == nil && model.confirmation == nil,
                    "Several lines into a bracketed-paste program asked first")
        report.append("  No question was asked.")

        // An empty pasteboard pastes nothing, and nothing from the general pasteboard.
        let empty = try await paste(into: bracketed, expectsNothing: true) { board.clearContents() }
        try require(empty.isEmpty && model.pendingPastePrompt == nil, "An empty pasteboard pasted \(Array(empty))")
        report.append("Empty pasteboard: nothing arrived and nothing was asked.")

        // Without bracketed paste, lines would run as they land, so the paste asks; the file behind them waits for the
        // answer and lands after them.
        model.selectSpace(id: plain.id)
        try await wait("The plain fixture did not come on screen") { model.activeSpaceID == plain.id }
        let waiting = try await paste(into: plain, expectsNothing: true) {
            let text = NSPasteboardItem()
            text.setString("one\ntwo", forType: .string)
            board.writeObjects([text, first as NSURL])
        }
        guard waiting.isEmpty, let prompt = model.pendingPastePrompt, prompt.reason == .wouldRun,
              prompt.message.contains("would run as soon as") else {
            throw Failure("Lines for a program without bracketed paste did not wait for a question: \(Array(waiting)), \(model.pendingPastePrompt?.message ?? "no question")")
        }
        try await wait("The question was not put on screen") { model.confirmation?.id == prompt.id }
        let beforeApproval = length(of: plain)
        model.answerConfirmation(prompt.id, allow: true)
        let approved = try await settled(plain, from: beforeApproval)
        let expected = Self.normalized("one\ntwo " + p1)
        guard Self.normalized(String(decoding: approved, as: UTF8.self)) == expected else {
            throw Failure("The approved paste arrived as \(String(decoding: approved, as: UTF8.self).debugDescription), expected \(expected.debugDescription)")
        }
        report.append("Without bracketed paste: lines and a file asked first (\"\(prompt.message)\"); nothing arrived until approved, then the lines, a space and the path, in that order.")

        let declined = try await paste(into: plain, expectsNothing: true) {
            let text = NSPasteboardItem()
            text.setString("three\nfour", forType: .string)
            board.writeObjects([text, second as NSURL])
        }
        guard declined.isEmpty, let second = model.pendingPastePrompt else {
            throw Failure("The second paste for the plain fixture did not ask")
        }
        try await wait("The second question was not put on screen") { model.confirmation?.id == second.id }
        let beforeDecline = length(of: plain)
        model.answerConfirmation(second.id, allow: false)
        let afterDecline = try await settled(plain, from: beforeDecline, expectsNothing: true)
        try require(afterDecline.isEmpty, "Declining let part of the paste through: \(Array(afterDecline))")
        report.append("Declining the same kind of paste let none of it through, the file behind the lines included.")

        model.selectSpace(id: "shell")
        try (report.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent("dictation-paste-report.txt"),
                                                           atomically: true, encoding: .utf8)
    }

    /// Starts `id`'s Space on the input recorder instead of its CLI.
    private func startFixture(_ id: String, mode: String, reader: URL, in scratch: URL) async throws -> Fixture {
        guard let index = model.spaces.firstIndex(where: { $0.id == id }) else { throw Failure("Missing fixture Space: \(id)") }
        let ready = scratch.appendingPathComponent("\(id)-ready"), output = scratch.appendingPathComponent("\(id)-input.bytes")
        let runtime = SpaceRuntime(definition: model.spaces[index].definition,
                                   resolution: CLIResolution(binaryPath: "/usr/bin/python3"))
        model.spaces[index] = runtime
        model.selectSpace(id: id)
        model.startSpace(id: id, overrideArguments: ["-I", reader.path, ready.path, output.path, mode])
        try await wait("The input recorder did not start in \(id)") {
            FileManager.default.fileExists(atPath: ready.path) && runtime.terminalState?.attachedPlatformView != nil
        }
        guard let view = runtime.terminalState?.attachedPlatformView as? ForeloopTerminalView, view.onAgentImagePaste != nil else {
            throw Failure("The \(id) fixture has no terminal with the agent image paste")
        }
        // The engine reads the recorder's bracketed paste switch before the first paste.
        try await Task.sleep(for: .milliseconds(300))
        return Fixture(id: id, view: view, output: output)
    }

    /// Writes the pasteboard with `write`, pastes it with Paste or Command-V, and returns what reached the fixture.
    private func paste(into fixture: Fixture, commandV: Bool = false, expectsNothing: Bool = false,
                       _ write: () -> Void) async throws -> Data {
        let before = length(of: fixture)
        let board = fixture.view.clipboard()
        board.clearContents()
        write()
        if commandV {
            guard window.makeFirstResponder(fixture.view),
                  let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: "v",
                                               charactersIgnoringModifiers: "v", isARepeat: false,
                                               keyCode: UInt16(kVK_ANSI_V)),
                  fixture.view.performKeyEquivalent(with: event) else {
                throw Failure("Command-V was not taken as a paste in \(fixture.id)")
            }
        } else {
            fixture.view.paste(nil)
        }
        return try await settled(fixture, from: before, expectsNothing: expectsNothing)
    }

    private func length(of fixture: Fixture) -> Int {
        (try? Data(contentsOf: fixture.output))?.count ?? 0
    }

    /// The fixture's input past `start` once it has stopped growing, or after a short wait when nothing should come.
    private func settled(_ fixture: Fixture, from start: Int, expectsNothing: Bool = false) async throws -> Data {
        func read() -> Data { (try? Data(contentsOf: fixture.output)) ?? Data() }
        var size = read().count
        var steady = 0
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(50))
            let now = read().count
            if now == size { steady += 1 } else { size = now; steady = 0 }
            if steady >= (expectsNothing ? 10 : 5), expectsNothing || size > start { break }
        }
        let data = read()
        return data.count > start ? data.subdata(in: start..<data.count) : Data()
    }

    /// The staged picture's path in a paste, escaped as pasted, after checking the file holds `picture` (or any PNG).
    private func staged(in received: Data, matching picture: Data?) throws -> String {
        let (pastes, _) = Self.pastes(in: received)
        guard let path = pastes.first(where: { $0.hasSuffix("pasted-image.png") }) else {
            throw Failure("No staged picture was pasted: \(pastes)")
        }
        let file = URL(fileURLWithPath: path.replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression))
        let staging = TerminalFileStaging.directory.resolvingSymlinksInPath().path
        guard file.resolvingSymlinksInPath().path.hasPrefix(staging), let data = try? Data(contentsOf: file),
              picture.map({ $0 == data }) ?? (NSBitmapImageRep(data: data) != nil && data.starts(with: [0x89, 0x50, 0x4E, 0x47])) else {
            throw Failure("The staged picture is missing or wrong: \(file.path)")
        }
        return path
    }

    /// The bracketed pastes in `data`, in order, and whatever arrived outside them.
    private static func pastes(in data: Data) -> (pastes: [String], outside: String) {
        var text = String(decoding: data, as: UTF8.self)[...]
        var pastes: [String] = []
        var outside = ""
        while let open = text.range(of: start) {
            outside += text[..<open.lowerBound]
            guard let close = text.range(of: end, range: open.upperBound..<text.endIndex) else { break }
            pastes.append(String(text[open.upperBound..<close.lowerBound]))
            text = text[close.upperBound...]
        }
        outside += text
        return (pastes, outside)
    }

    /// A paste's text with its line breaks written one way, as the engine may send a newline as a carriage return.
    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    private func wait(_ description: String, until ready: () -> Bool) async throws {
        for _ in 0..<60 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(description)
    }

    private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw Failure(message) }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
