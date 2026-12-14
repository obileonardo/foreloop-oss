import ForeloopCore
import Testing

private struct Paste: Identifiable, Equatable {
    let id: Int
}

/// #75: a paste that needs approval while another is being asked about waits its turn instead of being dropped.
@Test func aSecondApprovalWaitsInsteadOfBeingDropped() {
    var queue = ApprovalQueue<Paste>()
    queue.add(Paste(id: 1))
    #expect(queue.advance() == Paste(id: 1))
    queue.add(Paste(id: 2))
    queue.add(Paste(id: 3))
    #expect(queue.advance() == nil, "one question at a time")
    #expect(queue.all == [Paste(id: 1), Paste(id: 2), Paste(id: 3)])

    #expect(queue.remove(1) == Paste(id: 1))
    #expect(queue.advance() == Paste(id: 2), "the oldest waiting paste is asked next")
    #expect(queue.remove(2) == Paste(id: 2))
    #expect(queue.advance() == Paste(id: 3))
    #expect(queue.remove(3) == Paste(id: 3))
    #expect(queue.advance() == nil && queue.current == nil && queue.waiting.isEmpty)
}

@Test func aWaitingApprovalCanBeAnsweredOutOfTurnAndOnlyOnce() {
    var queue = ApprovalQueue<Paste>()
    for id in 1...3 { queue.add(Paste(id: id)) }
    _ = queue.advance()
    // Answered from Approvals while another is on screen.
    #expect(queue.remove(3) == Paste(id: 3))
    #expect(queue.current == Paste(id: 1) && queue.waiting == [Paste(id: 2)])
    #expect(queue.remove(3) == nil, "an answer to an answered paste does nothing")
    #expect(queue.remove(1) == Paste(id: 1))
    #expect(queue.advance() == Paste(id: 2))
}
