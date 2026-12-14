import Testing
@testable import ForeloopCore

@Test func aSpaceThatNeedsYouOutranksAWorkingAgent() {
    #expect(AgentFace.resolve(waits: [nil, .approval, nil], working: true) == .needsYou)
    #expect(AgentFace.resolve(waits: [.question], working: false) == .needsYou)
    #expect(AgentFace.resolve(waits: [.finished, .question], working: true) == .needsYou)
}

@Test func aWorkingAgentOutranksYourTurn() {
    #expect(AgentFace.resolve(waits: [nil, nil], working: true) == .working)
    // A finished turn is the person's turn: it never raises the face above working.
    #expect(AgentFace.resolve(waits: [.finished], working: true) == .working)
}

@Test func nothingPendingIsYourTurn() {
    #expect(AgentFace.resolve(waits: [], working: false) == .yourTurn)
    #expect(AgentFace.resolve(waits: [nil, .finished], working: false) == .yourTurn)
}

@Test func facesRiseInUrgency() {
    #expect(AgentFace.yourTurn < .working && AgentFace.working < .needsYou)
    #expect(AgentFace.allCases.max() == .needsYou)
    #expect(AgentFace.allCases.map(\.glyph) == ["o_o", "\u{25AE}_\u{25AE}", ">_<"])
}
