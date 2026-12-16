import Foundation

/// Original, short phrases. The phrase belongs to the action, the sound of it belongs to the layout.
package enum RetroCue: String, CaseIterable, Sendable {
    case welcome, login, send, question, approval, warning, complete, accept, cancel, tab, split, space, enabled

    case newTab, splitBelow, overview, back, layout, look, instruments
    case fold, palette, search, history, projects, settings, appearances
    case files, explore, approvals, activity, agents, channels, call
    case guest, newAgent, profile, shape, eyes, tint, saved
    case newChannel, created, member, removeMember, lead, channel, discussion
    case ownership, inbox, runs, tasks, note, postTask, summary
    case generate, saveSummary, confirm, terminalDone, runDone, runRequest, reply
    case refresh, openSpace, callEnd, quote, insertReply, sessions, closeSessions, projectWork, versions
    case taskAdded, taskDone, taskReopen, taskWorking, taskReview, taskDrop, clearWorkers, starter, duplicate, archive, restore, blink

    case modelList, agentPolicy, dismissPicker, layoutPicker
    case checkpoint, revertFiles, reviewRestore, reviewCommit, copyTasks, taskEdit, taskFilter
    case terminalPreferences, displayPreferences, notificationPreferences, profiles, shortcuts

    private typealias Note = (midi: Double, milliseconds: Double)
    private var notes: [Note] {
        switch self {
        case .layoutPicker: [(57, 18), (69, 22), (73, 39)]
        case .dismissPicker: [(73, 18), (0, 10), (61, 33)]
        case .modelList: [(78, 21), (85, 26), (73, 28)]
        case .agentPolicy: [(67, 38), (0, 15), (65, 26)]
        case .checkpoint: [(57, 19), (69, 28), (76, 48)]
        case .revertFiles: [(76, 25), (69, 25), (57, 64)]
        case .reviewRestore: [(74, 21), (71, 27), (0, 18), (62, 35)]
        case .reviewCommit: [(62, 20), (71, 29), (0, 14), (74, 37)]
        case .copyTasks: [(78, 20), (83, 30)]
        case .taskEdit: [(70, 16), (66, 23)]
        case .taskFilter: [(81, 24), (77, 20)]
        case .terminalPreferences: [(64, 18), (0, 16), (64, 18), (59, 28)]
        case .displayPreferences: [(70, 21), (77, 28)]
        case .notificationPreferences: [(79, 30), (84, 46)]
        case .profiles: [(60, 24), (0, 12), (67, 18), (64, 24)]
        case .shortcuts: [(80, 18), (74, 32)]
        case .newTab: [(67, 23), (74, 32)]
        case .splitBelow: [(65, 26), (53, 51)]
        case .overview: [(50, 28), (57, 30), (62, 38)]
        case .back: [(69, 32), (57, 40)]
        case .layout: [(59, 22), (66, 25), (71, 53)]
        case .look: [(73, 18), (80, 20), (85, 36)]
        case .instruments: [(54, 19), (0, 12), (66, 20), (61, 26)]
        case .fold: [(68, 14), (63, 14), (56, 30)]
        case .palette: [(75, 19), (82, 38)]
        case .search: [(82, 22), (78, 29)]
        case .history: [(69, 21), (62, 19), (55, 33)]
        case .projects: [(58, 38), (0, 14), (65, 20), (58, 26)]
        case .settings: [(64, 18), (0, 13), (71, 24), (68, 18)]
        case .appearances: [(71, 22), (76, 33)]
        case .files: [(70, 16), (73, 31)]
        case .explore: [(56, 24), (63, 26), (0, 16), (75, 37)]
        case .approvals: [(60, 20), (65, 22), (69, 30)]
        case .activity: [(72, 22), (0, 14), (72, 20), (79, 27)]
        case .agents: [(60, 26), (67, 33), (76, 43)]
        case .channels: [(55, 32), (62, 30), (69, 30)]
        case .call: [(69, 35), (0, 18), (81, 55)]
        case .guest: [(74, 25), (78, 26), (86, 54)]
        case .newAgent: [(64, 22), (72, 32), (79, 67)]
        case .profile: [(80, 26)]
        case .shape: [(76, 16), (81, 18)]
        case .eyes: [(84, 19), (0, 13), (84, 18)]
        case .tint: [(86, 28)]
        case .saved: [(65, 35), (72, 48), (77, 67)]
        case .newChannel: [(57, 27), (64, 27), (62, 18), (69, 57)]
        case .created: [(55, 40), (67, 36), (74, 76)]
        case .member: [(76, 18), (83, 24)]
        case .removeMember: [(77, 22), (70, 28)]
        case .lead: [(67, 21), (71, 21), (79, 41)]
        case .channel: [(59, 22), (64, 28)]
        case .discussion: [(67, 24), (0, 18), (70, 18), (70, 24)]
        case .ownership: [(58, 32), (70, 31)]
        case .inbox: [(77, 21), (74, 30)]
        case .runs: [(69, 22), (76, 23), (69, 35)]
        case .tasks: [(63, 20), (68, 18), (63, 24)]
        case .note: [(74, 22), (0, 14), (86, 22), (81, 46)]
        case .postTask: [(64, 27), (67, 32), (74, 51)]
        case .summary: [(69, 26), (72, 30), (76, 54)]
        case .generate: [(62, 18), (65, 18), (69, 18), (74, 18), (77, 42)]
        case .saveSummary: [(76, 29), (72, 34), (79, 67)]
        case .confirm: [(70, 39), (0, 14), (75, 61)]
        case .terminalDone: [(64, 42), (71, 44), (76, 81)]
        case .runDone: [(60, 28), (64, 33), (67, 39), (72, 66)]
        case .runRequest: [(62, 47), (0, 19), (69, 40), (74, 83)]
        case .reply: [(73, 18), (68, 18), (75, 30)]
        case .quote: [(79, 26), (0, 11), (72, 33)]
        case .insertReply: [(64, 25), (74, 25), (81, 40)]
        case .sessions: [(59, 22), (66, 36)]
        case .closeSessions: [(66, 20), (59, 25)]
        case .projectWork: [(56, 34), (0, 12), (68, 48)]
        case .versions: [(74, 23), (67, 20), (63, 30)]
        case .taskAdded: [(68, 31), (72, 24), (80, 40)]
        case .taskDone: [(71, 28), (78, 25), (83, 55)]
        case .taskReopen: [(83, 19), (78, 24), (71, 36)]
        case .taskWorking: [(61, 24), (68, 20), (73, 28)]
        case .taskReview: [(76, 30), (0, 24), (74, 54)]
        case .taskDrop: [(69, 20), (62, 28)]
        case .clearWorkers: [(73, 16), (69, 16), (64, 16), (57, 34)]
        case .starter: [(62, 19), (71, 25)]
        case .duplicate: [(57, 21), (64, 20), (0, 10), (64, 29)]
        case .archive: [(64, 19), (60, 24), (52, 33)]
        case .restore: [(52, 22), (60, 26), (64, 38)]
        case .blink: [(83, 16), (0, 12), (78, 17)]
        case .refresh: [(70, 21), (65, 19), (70, 32)]
        case .openSpace: [(57, 18), (64, 18), (69, 41)]
        case .callEnd: [(81, 28), (69, 68)]
        case .welcome: [(57, 68), (64, 52), (71, 64), (76, 132)]
        case .login: [(62, 52), (69, 72), (74, 125)]
        case .send: [(72, 27), (79, 44)]
        case .question: [(71, 76), (0, 32), (78, 116)]
        case .approval: [(64, 54), (0, 36), (64, 54), (71, 108)]
        case .warning: [(58, 90), (0, 32), (52, 148)]
        case .complete: [(67, 48), (71, 56), (74, 60), (83, 142)]
        case .accept: [(69, 40), (76, 67)]
        case .cancel: [(67, 39), (62, 62)]
        case .tab: [(74, 38)]
        case .split: [(60, 34), (72, 48)]
        case .space: [(63, 25)]
        case .enabled: [(64, 46), (0, 22), (76, 34), (71, 30), (76, 70)]
        }
    }

    var priority: Int {
        switch self {
        case .warning, .approval, .question, .runRequest: 3
        case .complete, .enabled, .login, .terminalDone, .runDone: 2
        case .send, .welcome, .accept, .cancel, .saved, .created, .confirm, .postTask, .note, .saveSummary: 1
        default: 0
        }
    }

    /// The movement behind the action. It stays the same in every layout, so an action is recognisable anywhere.
    var gesture: CueGesture {
        switch self {
        case .tab, .space, .channel, .profile, .tint, .shape, .eyes, .blink, .taskFilter: .tick
        case .palette, .search, .history, .projects, .settings, .appearances, .files, .explore, .approvals, .activity,
             .agents, .channels, .discussion, .ownership, .inbox, .runs, .tasks, .projectWork, .versions, .sessions,
             .overview, .layoutPicker, .modelList, .agentPolicy, .instruments, .terminalPreferences, .displayPreferences,
             .notificationPreferences, .profiles, .shortcuts, .openSpace, .reviewRestore, .reviewCommit, .newAgent,
             .newChannel, .call: .open
        case .back, .fold, .dismissPicker, .closeSessions, .callEnd, .cancel: .close
        case .look, .layout, .lead, .starter, .quote, .reply, .taskEdit, .taskWorking, .taskReopen, .refresh: .choose
        case .newTab, .split, .splitBelow, .member, .guest, .taskAdded, .duplicate, .insertReply, .copyTasks, .note,
             .restore: .add
        case .removeMember, .taskDrop, .clearWorkers, .archive, .revertFiles: .remove
        case .saved, .created, .saveSummary, .checkpoint, .accept, .send, .postTask, .generate, .confirm: .commit
        case .warning, .approval, .question, .runRequest, .taskReview: .alert
        case .complete, .terminalDone, .runDone, .taskDone, .summary, .welcome, .login, .enabled: .finish
        }
    }

    package var level: CueLevel {
        switch self {
        case .warning, .approval, .question, .runRequest: .attention
        case .complete, .terminalDone, .runDone, .login, .welcome, .enabled: .arrival
        case .saved, .created, .send, .accept, .cancel, .confirm, .postTask, .saveSummary, .checkpoint, .revertFiles, .taskDone, .callEnd, .guest, .call: .outcome
        default: gesture == .tick ? .frequent : .navigation
        }
    }

    /// Sounds heard many times a minute get three takes, so a repeat never sounds mechanical.
    package var takes: Int { gesture == .tick || self == .send ? 3 : 1 }

    /// A 16-bit stereo WAV of this cue as the layout would make it.
    package func wave(_ layout: WorkspaceLayout, take: Int = 0) -> Data {
        let seed = rawValue.utf8.reduce(UInt64(0xCBF2_9CE4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        let (left, right) = CueSynth.render(
            notes.map { ($0.midi, $0.milliseconds) }, gesture: gesture, level: level, voice: .of(layout), seed: seed, take: take)
        var samples = [Int16]()
        samples.reserveCapacity(left.count * 2)
        for (a, b) in zip(left, right) {
            samples.append(Int16((a * 32767).rounded()).littleEndian)
            samples.append(Int16((b * 32767).rounded()).littleEndian)
        }
        var bytes = Data()
        func ascii(_ text: String) { bytes.append(contentsOf: text.utf8) }
        func word<T: FixedWidthInteger>(_ number: T) {
            withUnsafeBytes(of: number.littleEndian) { bytes.append(contentsOf: $0) }
        }
        let size = UInt32(samples.count * 2)
        ascii("RIFF")
        word(36 + size)
        ascii("WAVEfmt ")
        word(UInt32(16))
        word(UInt16(1))
        word(UInt16(2))
        word(UInt32(CueSynth.sampleRate))
        word(UInt32(CueSynth.sampleRate * 4))
        word(UInt16(4))
        word(UInt16(16))
        ascii("data")
        word(size)
        samples.withUnsafeBytes { bytes.append(contentsOf: $0) }
        return bytes
    }
}

/// Suppress bursts from hooks and key repeats. An approval can interrupt a navigation tick.
package struct CueGate {
    package init() {}
    private var recent = [RetroCue: TimeInterval]()
    private var previous: RetroCue?
    private var last = -Double.infinity

    package mutating func allow(_ cue: RetroCue, enabled: Bool, now: TimeInterval) -> Bool {
        guard enabled else { return false }
        let cooldown = cue == .send ? 0.65 : cue.priority > 1 ? 0.8 : 0.09
        if let prior = recent[cue], now - prior < cooldown { return false }
        if let previous, now - last < (previous.priority >= 2 ? 0.32 : 0.075),
           cue.priority <= previous.priority { return false }
        previous = cue
        recent[cue] = now
        last = now
        return true
    }
}
