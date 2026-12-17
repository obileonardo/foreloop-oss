@testable import ForeloopCore
import Testing

@Test func aStableNeighbourDoesNotKeepAnIdlePaneOpen() {
    let start = ShellCloseCheck.Sample(starting: [2: 20], foreground: [3: 30], busy: [2, 3])
    let idle = ShellCloseCheck.Sample(idle: [2: 20], foreground: [3: 30], busy: [3])
    var check = ShellCloseCheck(start)
    let first = check.settled(idle, targetIdle: true)
    let second = check.settled(idle, targetIdle: true)
    #expect(!first && second)
}

@Test func requireConsecutiveObservationsOfTheOriginalShellAndOtherJobs() {
    let start = ShellCloseCheck.Sample(starting: [2: 20], foreground: [3: 30], busy: [2, 3])
    let idle = ShellCloseCheck.Sample(idle: [2: 20], foreground: [3: 30], busy: [3])
    for interrupted in [
        ShellCloseCheck.Sample(),
        .init(idle: [2: 21], foreground: [3: 30], busy: [3]),
        .init(idle: [2: 20], foreground: [3: 31], busy: [3]),
        .init(idle: [4: 20], foreground: [3: 30], busy: [3]),
        .init(idle: [2: 20], foreground: [3: 30], busy: [3, 4]),
        .init(idle: [2: 20]),
        start
    ] {
        var check = ShellCloseCheck(start)
        let answers = [idle, interrupted, idle].map { check.settled($0, targetIdle: true) }
        #expect(answers == [false, false, false])
    }
    var check = ShellCloseCheck(start)
    let answers = [true, false, true, true].map { check.settled(idle, targetIdle: $0) }
    #expect(answers == [false, false, false, true])
}

@Test func missingBackgroundJobsAndUnknownOwnersNeverCountAsIdle() {
    for start in [ShellCloseCheck.Sample(starting: [2: 20], busy: [2, 3]),
                  .init(foreground: [3: 30], busy: [3]), .init(busy: [2])] {
        var check = ShellCloseCheck(start)
        let answers = (0..<3).map { _ in check.settled(.init(idle: [2: 20]), targetIdle: true) }
        #expect(!answers.contains(true))
    }
}
