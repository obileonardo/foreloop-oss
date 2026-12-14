import Foundation
import ForeloopCore
import Testing

@Test func quotePreservesTheSelectionAndNeverAddsReturn() throws {
    let choice = try #require(TerminalQuote("First\r\n\r\n  français\r中文\nEspañol"))
    #expect(choice.message(reply: "Which part?\r\n") == "> First\n> \n>   français\n> 中文\n> Español\n\nWhich part?")
    #expect(choice.message(reply: "\t   ") == nil)
}

@Test func quoteRejectsOversizedOrEmptyInputAndRemovesControlCharacters() throws {
    #expect(TerminalQuote(String(repeating: "A", count: TerminalQuote.limit + 1)) == nil)
    #expect(TerminalQuote("\u{1B}\u{0}\n") == nil)
    let quote = try #require(TerminalQuote("a\u{1B}[201~\u{202E}b\u{2028}c"))
    #expect(quote.message(reply: "d\u{03}e") == "> a[201~b\n> c\n\nde")
}

@Test func copyDefaultsOnAndRespectsASavedOptOut() throws {
    #expect(TerminalSettings().copyOnSelect)
    let saved = try JSONDecoder().decode(TerminalSettings.self, from: Data(#"{"copyOnSelect":false,"profiles":[]}"#.utf8))
    #expect(!saved.copyOnSelect)
}

@Test func quoteActionDefaultsOnAndPersistsSeparatelyFromCopy() throws {
    #expect(TerminalSettings().showsQuoteOnSelect)
    let old = Data(#"{"copyOnSelect":false,"profiles":[]}"#.utf8)
    var settings = try JSONDecoder().decode(TerminalSettings.self, from: old)
    #expect(settings.showsQuoteOnSelect && !settings.copyOnSelect)
    settings.quoteOnSelect = false
    settings.copyOnSelect = true
    let saved = try JSONDecoder().decode(TerminalSettings.self, from: JSONEncoder().encode(settings))
    #expect(!saved.showsQuoteOnSelect && saved.copyOnSelect)
}

@Test func oneLineQuotePreservesIndentationAndNeutralizesLineEndings() throws {
    let choice = try #require(TerminalQuote("  first\r\n  next\u{2028}last"))
    #expect(choice.message(reply: "Please\rcheck\n", singleLine: true) == "“  first ↵   next ↵ last”  Please ↵ check")
}
