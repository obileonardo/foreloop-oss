import Foundation
import Testing
@testable import ForeloopCore

@Test func pairedSpacesKeepFocusWhenResizedOrSwapped() throws {
    var pair = try #require(SpacePair(left: "shell", right: "codex"))
    #expect(pair.focused == "shell" && pair.leftFraction == 0.60)
    pair.select("codex")
    pair.resize(to: 0.64)
    pair.swapSides()
    #expect(pair.left == "codex" && pair.right == "shell" && pair.focused == "codex" && pair.leftFraction == 0.64)
    pair.select("gemini")
    #expect(pair.left == "gemini" && pair.right == "shell" && pair.focused == "gemini")
    #expect(SpacePair(left: "shell", right: "shell") == nil)
    let previous = try JSONDecoder().decode(TerminalSettings.self, from: Data(#"{"copyOnSelect":false,"profiles":[]}"#.utf8))
    #expect(previous.spacePair == nil)
    var settings = previous
    settings.spacePair = pair
    #expect(try JSONDecoder().decode(TerminalSettings.self, from: JSONEncoder().encode(settings)).spacePair == pair)
}

@Test func pairedSpacesRetainTheSavedWidthAcrossSmallWindows() throws {
    var pair = try #require(SpacePair(left: "shell", right: "claude"))
    pair.resize(to: 0.9)
    #expect(pair.leftFraction == 0.65 && pair.displayedFraction(width: 1000) == 0.65)
    #expect(pair.displayedFraction(width: 400) == 0.5)
    #expect(abs((1 - pair.displayedFraction(width: 500)) * 500 - 208) < 0.001)
    pair.resize(to: .nan)
    #expect(pair.leftFraction == 0.65)
}

@Test func reopeningThePartnerPickerPreservesWidthAndSeatOrder() throws {
    var pair = try #require(SpacePair(left: "shell", right: "codex"))
    pair.resize(to: 0.55)
    pair.openBeside("codex")
    #expect(pair.focused == "codex" && pair.left == "shell" && pair.right == "codex")
    pair.openBeside("gemini")
    #expect(pair.focused == "codex" && pair.left == "gemini" && pair.right == "codex" && pair.leftFraction == 0.55)
}
