import Foundation
import Testing
@testable import ForeloopCore

@Test func localInviteIsBoundToRoleAndAttempt() throws {
    let host = try #require(CallInvite(port: 51423))
    let guest = try #require(CallInvite(code: host.code))
    let nonce = UUID()
    let proof = guest.proof(nonce, guest: "Sam")
    #expect(host.verifies(proof, nonce: nonce, guest: "Sam"))
    #expect(!host.verifies(proof, nonce: nonce))
    #expect(!host.verifies(proof, nonce: UUID(), guest: "Sam"))
    #expect(!host.verifies(proof, nonce: nonce, guest: "Alex"))
    #expect(CallInvite(code: "80." + UUID().uuidString) == nil)
    #expect(CallInvite(code: "remote.host:51423") == nil)
    #expect(CallMessage.name(" \nSam\u{202e} ") == "Sam")
}

@Test func callWireBoundsAndKnownMessages() throws {
    let data = Data([1, 2, 3, 4])
    let message = CallMessage.sound(rate: 48000, pcm: data)
    let wire = try #require(message.packet())
    #expect(CallMessage.length(wire.prefix(4)) == wire.count - 4)
    #expect(try JSONDecoder().decode(CallMessage.self, from: wire.dropFirst(4)) == message)
    let declined = try #require(CallMessage.declined.packet())
    #expect(try JSONDecoder().decode(CallMessage.self, from: declined.dropFirst(4)) == .declined)
    #expect(CallMessage.length(Data([255, 255, 255, 255])) == nil)
    #expect(CallMessage.length(Data(count: 4)) == nil)
    #expect(CallMessage.cast(String(repeating: "x", count: CallMessage.maximumFrame)).packet() == nil)
    #expect(!CallMessage.validAudio(rate: 0, pcm: data))
    #expect(!CallMessage.validAudio(rate: 48000, pcm: Data([1])))
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(CallMessage.self, from: Data(#"{"input":{"key":"Return"}}"#.utf8))
    }
}

@Test func localCastFiltersKnownSecretsAndRequiresVisibleLivePane() {
    let rows = ["Build complete", "FIXTURE_TOKEN=sample-hidden", "visible"]
    #expect(CallMessage.preview(rows, secure: false, atBottom: true) == "Build complete\nFIXTURE_TOKEN=[REDACTED]\nvisible")
    #expect(CallMessage.preview(rows, secure: true, atBottom: true) == nil)
    #expect(CallMessage.preview(rows, secure: false, atBottom: false) == nil)
    #expect(CallMessage.preview(["-----BEGIN PRIVATE KEY-----"], secure: false, atBottom: true) == nil)
}

@Test func aSharedPaneShowsItsWholeWidthDownToTheNewestLine() {
    #expect(CallMessage.visibleRows("one\n\n  two \n   \n\n") == "one\n\n  two ")
    #expect(CallMessage.visibleRows("\n \n").isEmpty)
    // 126 letters at 7.2 points each, in the 516 points the call window used to leave.
    let size = CallMessage.fontSize(12, lineWidth: 126 * 7.2, available: 516)
    #expect(size < 12 && 126 * 7.2 * size / 12 <= 516)
    #expect(CallMessage.fontSize(12, lineWidth: 300, available: 516) == 12)
}
