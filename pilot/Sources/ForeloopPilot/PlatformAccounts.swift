import ForeloopCore
import Foundation

struct PlatformAccount: Identifiable, Sendable {
    enum Status: Equatable, Sendable {
        case installed, missing, signedIn, signedOut, checkInCLI

        var label: String {
            switch self {
            case .installed: "Installed"
            case .missing: "Missing CLI"
            case .signedIn: "Signed in"
            case .signedOut: "Sign-in needed"
            case .checkInCLI: "Check in CLI"
            }
        }
    }

    let definition: SpaceDefinition
    let binary: String?
    let status: Status
    let version: String?
    var plan: MeterPlan? = nil
    var id: String { definition.id }

    var loginArguments: [String]? {
        switch id {
        case "codex": ["login"]
        case "claude": ["auth", "login"]
        default: nil
        }
    }

    static func read(definition: SpaceDefinition, binary: String?) -> Self {
        guard let binary else { return Self(definition: definition, binary: nil, status: .missing, version: nil) }
        let status: Status
        var plan: MeterPlan?
        switch definition.id {
        case "shell": status = .installed
        case "codex":
            status = codexStatus(CLIQuery.run(binary, arguments: ["login", "status"], includeStderr: true))
        case "claude":
            let result = CLIQuery.run(binary, arguments: ["auth", "status"])
            status = claudeStatus(result)
            if status == .signedIn, let result { plan = MeterPlan.claude(status: result.bytes) }
        default: status = .checkInCLI
        }
        let raw = CLIQuery.run(binary, arguments: ["--version"], includeStderr: true)
        return Self(definition: definition, binary: binary, status: status, version: version(raw), plan: plan)
    }

    private static func codexStatus(_ result: CLIQuery.Result?) -> Status {
        guard let result, let report = String(data: result.bytes, encoding: .utf8)?.lowercased() else { return .checkInCLI }
        let lines = report.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        if result.code == 0, lines.contains(where: { $0 == "logged in" || $0.hasPrefix("logged in using ") }) { return .signedIn }
        if result.code == 1, lines.contains(where: { $0 == "not logged in" }) { return .signedOut }
        return .checkInCLI
    }

    private static func claudeStatus(_ result: CLIQuery.Result?) -> Status {
        guard let result, let value = try? JSONSerialization.jsonObject(with: result.bytes) as? [String: Any] else { return .checkInCLI }
        if result.code == 0, value["loggedIn"] as? Bool == true { return .signedIn }
        if result.code == 1, value["loggedIn"] as? Bool == false { return .signedOut }
        return .checkInCLI
    }

    private static func version(_ result: CLIQuery.Result?) -> String? {
        guard let result, result.code == 0, let text = String(data: result.bytes, encoding: .utf8),
              let range = text.range(of: #"(?<![\w.])v?\d+\.\d+(?:\.\d+)?(?:[-+][A-Za-z0-9.\-]+)?\b"#,
                                     options: .regularExpression) else { return nil }
        return String(text[range])
    }
}
