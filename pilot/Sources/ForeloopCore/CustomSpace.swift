import Foundation

public struct CustomSpace: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name = ""
    public var executable = ""
    public var arguments: [String] = []

    public init() {}

    public var spaceID: String { "custom-" + id.uuidString.lowercased() }

    public func definition(slot: Int) -> SpaceDefinition {
        SpaceDefinition(id: spaceID, slot: slot, name: name, shortLabel: String(name.prefix(2)).uppercased(),
                        binaryCandidates: [executable], launchArguments: arguments,
                        usageHint: "No provider meter", installHint: "Choose an available executable.",
                        summary: "Custom Space running " + (executable as NSString).abbreviatingWithTildeInPath)
    }

    public func validated() throws -> Self {
        var draft = self
        draft.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard draft.hasValidConfiguration else { throw ValidationError.invalidConfiguration }
        guard let binary = draft.resolution.binaryPath else { throw ValidationError.unavailableExecutable }
        draft.executable = binary
        return draft
    }

    public var resolution: CLIResolution {
        guard executable.hasPrefix("/"), !SafetyGuards.isExcludedPath(executable) else { return CLIResolution(binaryPath: nil) }
        let file = URL(fileURLWithPath: executable).resolvingSymlinksInPath()
        guard !SafetyGuards.isExcludedPath(file.path),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isExecutableFile(atPath: file.path) else { return CLIResolution(binaryPath: nil) }
        return CLIResolution(binaryPath: file.path)
    }

    var hasValidConfiguration: Bool {
        let values = [name, executable] + arguments
        return !name.isEmpty && name.count <= 48 && executable.hasPrefix("/") && arguments.count <= 48
            && values.allSatisfy { value in
                value.utf8.count <= 4_096 && !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
                    && SafetyGuards.redactSecrets(in: value) == value
            }
            && !arguments.contains {
                $0.range(of: #"(?i)^--?(?:api[-_]?key|(?:access[-_]?)?token|password|secret)(?:=|$)"#, options: .regularExpression) != nil
            }
    }

    public enum ValidationError: LocalizedError {
        case invalidConfiguration, unavailableExecutable

        public var errorDescription: String? {
            switch self {
            case .invalidConfiguration: "Check the name and launch arguments. Use the CLI’s own sign-in for credentials."
            case .unavailableExecutable: "Choose an available executable using its absolute path."
            }
        }
    }
}
