// Logs every change to a pasteboard, to see what an app such as a dictation app leaves on it, and in what steps.
// It never prints clipboard text, file names or links: only when, the change count, how many items, each item's
// types with their sizes in bytes, and for a file only its extension.
//
// Usage: swift pilot/scripts/pasteboard-log.swift [--seconds N] [--pasteboard NAME]
//   --seconds N         stop after N seconds (default 300); Control-C stops it sooner
//   --pasteboard NAME   watch a named pasteboard instead of the general one (for testing)
import AppKit
import Foundation

var seconds = 300.0
var board = NSPasteboard.general
var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    switch argument {
    case "--seconds": seconds = arguments.popFirst().flatMap(Double.init) ?? seconds
    case "--pasteboard": board = arguments.popFirst().map { NSPasteboard(name: NSPasteboard.Name($0)) } ?? board
    default:
        print("Usage: swift pilot/scripts/pasteboard-log.swift [--seconds N] [--pasteboard NAME]")
        exit(2)
    }
}
setvbuf(stdout, nil, _IOLBF, 0)

let clock = DateFormatter()
clock.dateFormat = "HH:mm:ss.SSS"
let started = Date()
let fileList = NSPasteboard.PasteboardType("NSFilenamesPboardType")

/// A file's extension, or "(none)"; never its name.
func extensionOf(_ path: String) -> String {
    let ext = (path as NSString).pathExtension
    return ext.isEmpty ? "(none)" : "." + ext.lowercased()
}

/// What a type holds, without its contents.
func describe(_ type: NSPasteboard.PasteboardType, in item: NSPasteboardItem) -> String {
    let size = item.data(forType: type).map { "\($0.count) bytes" } ?? "no data"
    var note = ""
    if type == .fileURL || type == .URL, let value = item.string(forType: type), let url = URL(string: value) {
        note = url.isFileURL ? ", file " + extensionOf(url.path) : ", a link"
    } else if type == fileList, let paths = item.propertyList(forType: type) as? [String] {
        note = ", \(paths.count) file(s): " + paths.map(extensionOf).joined(separator: " ")
    }
    return "\(type.rawValue) (\(size)\(note))"
}

/// Each item's types, read without their contents: a writer clears the pasteboard (which is what counts as a change)
/// and then adds to it, so the same change can grow after it was first read.
func shape() -> [[String]] {
    (board.pasteboardItems ?? []).map { $0.types.map(\.rawValue) }
}

func log(change: Int, since last: Int) {
    let elapsed = Int(Date().timeIntervalSince(started) * 1000)
    let items = board.pasteboardItems ?? []
    let note = change == last ? "  (written to since it was last read)"
        : change - last > 1 ? "  (\(change - last) changes since the last read; the ones between were not seen)" : ""
    print("+\(elapsed) ms  \(clock.string(from: Date()))  change \(change)  \(items.count) item(s)\(note)")
    for (index, item) in items.enumerated() {
        print("  item \(index):")
        for type in item.types { print("    " + describe(type, in: item)) }
    }
}

print("Watching \(board.name == .general ? "the general pasteboard" : "pasteboard \(board.name.rawValue)") for \(Int(seconds)) s. No text, names or links are printed.")
var last = board.changeCount
var lastShape = shape()
print("+0 ms  \(clock.string(from: started))  change \(last) at start")
while Date().timeIntervalSince(started) < seconds {
    let change = board.changeCount
    let current = shape()
    if change != last || current != lastShape {
        log(change: change, since: last)
        last = change
        lastShape = current
    }
    usleep(2_000)
}
print("Stopped after \(Int(seconds)) s.")
