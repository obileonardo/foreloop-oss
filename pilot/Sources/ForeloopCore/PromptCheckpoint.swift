import Darwin
import Foundation
import os

/// The automatic restore point of one request. It starts with the first key and may finish after Return,
/// so sending never waits for it and a fast request still gets one. What it saves always predates Return.
package final class PromptCheckpoint: Sendable {
    /// The project changed after the request was sent and before its files were read.
    struct TooLate: Error {}

    /// No restore point. `passing` means the next request may well get one. Otherwise something about the project
    /// prevents them, such as its size or a checkout without a branch.
    package struct Missed: Error { package let passing: Bool }

    private let project: RegisteredProject
    private let versions: ProjectVersions
    private let sent = OSAllocatedUnfairLock<Int?>(initialState: nil)
    private let draft: Task<Result<ProjectVersions.Checkpoint, any Error>, Never>

    package init(project: RegisteredProject, versions: ProjectVersions) {
        self.project = project
        self.versions = versions
        draft = Self.start(project, versions, sent)
    }

    /// Call as Return is pressed, before the terminal receives it.
    package func send() {
        var now = timespec()
        clock_gettime(CLOCK_REALTIME, &now)
        let time = Self.nanoseconds(now)
        sent.withLock { if $0 == nil { $0 = time } }
    }

    package func cancel() { draft.cancel() }

    /// A request whose draft could not be captured, for example while another agent kept saving files, gets one
    /// more try from the moment it was sent.
    package func checkpoint() async throws(Missed) -> ProjectVersions.Checkpoint {
        var result = await withTaskCancellationHandler { await draft.value } onCancel: { draft.cancel() }
        if case .failure(let error) = result, !(error is TooLate), !draft.isCancelled, sent.withLock({ $0 }) != nil {
            let last = Self.start(project, versions, sent)
            result = await withTaskCancellationHandler { await last.value } onCancel: { last.cancel() }
        }
        switch result {
        case .success(let saved): return saved
        case .failure(let error):
            let reason = error as? ProjectVersions.Failure
            throw Missed(passing: error is TooLate || reason == .busy || reason == .stale)
        }
    }

    private static func start(_ project: RegisteredProject, _ versions: ProjectVersions,
                              _ sent: OSAllocatedUnfairLock<Int?>) -> Task<Result<ProjectVersions.Checkpoint, any Error>, Never> {
        Task.detached(priority: .userInitiated) {
            var attempt = 0
            while true {
                do {
                    return .success(try versions.capture(project: project, reason: .prompt) { sent.withLock { $0 } })
                } catch let error as ProjectVersions.Failure where error == .busy || error == .stale {
                    // Another pane holds the archive, or a file was saved while it was being read. Both pass.
                    attempt += 1
                    guard attempt < 30 else { return .failure(error) }
                    do { try await Task.sleep(for: .milliseconds(min(200, 20 * attempt))) } catch { return .failure(error) }
                } catch {
                    return .failure(error)
                }
            }
        }
    }

    /// Only APFS is trusted to order a change against Return. Others round times to a second or more,
    /// and a server keeps its own clock.
    static func hasExactTimes(_ folder: Int32) -> Bool {
        var volume = statfs()
        guard fstatfs(folder, &volume) == 0 else { return false }
        return withUnsafeBytes(of: volume.f_fstypename) { $0.starts(with: "apfs\0".utf8) }
    }

    static func nanoseconds(_ time: timespec) -> Int { time.tv_sec * 1_000_000_000 + time.tv_nsec }
}
