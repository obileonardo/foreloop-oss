import Foundation
import ForeloopCore
import UserNotifications

struct CommandCompletion: Sendable {
    let space: String
    let durationNanos: UInt64
    let exitCode: Int?

    var seconds: Int { Int(durationNanos / 1_000_000_000) }
}

@MainActor
final class CommandNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CommandNotifications()

    func authorize() async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        return (try? await center.requestAuthorization(options: [.alert])) == true
    }

    func publish(_ completion: CommandCompletion) {
        let content = UNMutableNotificationContent()
        content.title = "\(completion.space) command completed"
        if let exitCode = completion.exitCode {
            content.body = "\(completion.seconds) seconds · Exit \(exitCode)"
        } else {
            content.body = "\(completion.seconds) seconds"
        }
        publish(content)
    }

    func publishAgent(_ name: String, _ notice: SpaceAttention) {
        let content = UNMutableNotificationContent()
        content.title = name
        switch notice {
        case .approval: content.body = InterfaceLanguage.text("Needs your approval")
        case .question: content.body = InterfaceLanguage.text("Asked you a question")
        case .finished: content.body = InterfaceLanguage.text("Finished a turn")
        }
        publish(content)
    }

    func publishClaudeTurn() {
        let content = UNMutableNotificationContent()
        content.title = "Claude finished a turn"
        publish(content)
    }

    private func publish(_ content: UNMutableNotificationContent) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
