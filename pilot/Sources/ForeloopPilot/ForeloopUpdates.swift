import AppKit
import ForeloopCore
import SwiftUI

@MainActor
final class ForeloopUpdates: ObservableObject {
    enum Status {
        case checking, offer(PrivateUpdate), installing, message(String, String)
    }

    @Published private(set) var status: Status?
    private var timer: Timer?
    private var working = false
    private let defaults = UserDefaults.standard
    private let deferred = "update.remindAfter."
    private let service = PrivateUpdateService()
    private var nextCheck = Date.distantPast

    var command: String {
        switch status {
        case .checking: "Checking for Updates…"
        case .installing: "Installing Update…"
        default: "Check for Updates…"
        }
    }

    func start() {
        guard BuildVariant.isDaily, timer == nil else { return }
        let timer = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
        nextCheck = Date(timeIntervalSinceNow: 10)
        timer.fireDate = Date(timeIntervalSinceNow: 12)
        timer.tolerance = 5
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func checkIfDue() {
        guard timer != nil, NSApp.isActive, Date() >= nextCheck, status == nil else { return }
        check(manual: false)
    }

    func check(manual: Bool = true) {
        guard BuildVariant.isDaily else {
            status = .message("Foreloop Test", "Updates are available in the installed daily app.")
            return
        }
        if manual {
            if case .installing = status { return }
            status = .checking
        }
        guard !working else { return }
        working = true
        nextCheck = Date(timeIntervalSinceNow: 6 * 3600)
        Task {
            defer { working = false }
            do {
                let result = try await Task.detached(priority: .utility) { [service] in
                    try service.check()
                }.value
                if let result {
                    let until = defaults.object(forKey: deferred + result.version) as? Date ?? .distantPast
                    if status != nil || Date() >= until { status = .offer(result) }
                } else if status != nil {
                    let message = service.isPublic ? "You have the latest release." : "You have the latest private release."
                    status = .message("Foreloop is up to date", message)
                }
            } catch {
                let failure = error as? UpdateFailure
                let setup = failure == .missingCLI || failure == .signIn
                let key = "update.nextSetupHint"
                if status != nil || (setup && (defaults.object(forKey: key) as? Date ?? .distantPast) <= Date()) {
                    if setup { defaults.set(Date(timeIntervalSinceNow: 7 * 86400), forKey: key) }
                    report(error)
                }
            }
        }
    }

    func dismiss() {
        if case .offer(let update) = status {
            defaults.set(Date(timeIntervalSinceNow: 86400), forKey: deferred + update.version)
        }
        status = nil
    }

    func install() {
        guard BuildVariant.isDaily, case .offer(let update) = status, !working else { return }
        working = true
        status = .installing
        Task {
            defer { working = false }
            do {
                try await Task.detached(priority: .utility) { [service] in try service.install(update) }.value
                status = .message("Foreloop \(update.version) installed", "Your sessions are still running. Finish your work, then quit and reopen Foreloop to use the update.")
            } catch { report(error) }
        }
    }

    private func report(_ error: Error) {
        let detail: String
        switch error as? UpdateFailure {
        case .missingCLI:
            detail = "Install GitHub CLI with brew install gh, then run gh auth login for github.com in Shell. Choose Check for Updates again."
        case .signIn:
            detail = "Check your connection and run gh auth status in Shell. If needed, use gh auth login with an account that can read the private Foreloop repository."
        case .unavailable:
            detail = service.isPublic
                ? "Check your internet connection and try again."
                : "Check your connection and your GitHub account’s access to the private Foreloop repository, then try again."
        case .reopen:
            status = .message("Foreloop has changed on disk", "Finish your work, then quit and reopen Foreloop before checking again.")
            return
        case .location:
            detail = "Move Foreloop.app to a writable Applications folder on this Mac, then reopen it."
        case .wrongApp, .unsafeArchive, .invalidRelease:
            detail = service.isPublic
                ? "The release could not be verified for this Mac. Your app was left in place."
                : "The private release could not be verified for this Mac. Your app was left in place."
        default:
            detail = "Check free space and write access to your Applications folder, then try again."
        }
        status = .message("Couldn’t update Foreloop", detail)
    }

    func preview(_ update: PrivateUpdate) {
        guard !BuildVariant.isDaily else { return }
        status = .offer(update)
    }
}

/// Automatic offers never transfer keyboard focus or resize a running terminal.
struct UpdateNotice: View {
    @ObservedObject var updates: ForeloopUpdates
    let style: WorkspaceStyle

    var body: some View {
        if let status = updates.status {
            VStack(alignment: .leading, spacing: 10) {
                switch status {
                case .checking:
                    progress("Checking for updates…")
                case .installing:
                    progress("Downloading and verifying Foreloop…")
                case .offer(let update):
                    title("Foreloop \(update.version) is available")
                    Text("Your sessions will stay open. The update takes effect the next time you open Foreloop.")
                    HStack {
                        Button("Remind Me Tomorrow", action: updates.dismiss).quietButton(style)
                        Spacer()
                        Button("Install Update", action: updates.install)
                    }
                case .message(let heading, let detail):
                    title(heading)
                    Text(detail).textSelection(.enabled)
                    HStack { Spacer(); Button("Close", action: updates.dismiss) }
                }
            }
            .font(style.uiFont(size: 12)).foregroundStyle(style.ink)
            .surfaceChrome(style)
            .padding(16).frame(width: 382, alignment: .leading)
            .background(style.sidebar, in: .rect(cornerRadius: style.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: style.controlRadius).stroke(style.border) }
            .padding(.top, 64).padding(.trailing, 24)
            .accessibilityElement(children: .contain)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(style.uiFont(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 10) { ProgressView().controlSize(.small); title(text) }
    }
}
