import Foundation

public struct AgentProfile: Codable, Equatable, Identifiable, Sendable {
    public enum Avatar: String, Codable, CaseIterable, Identifiable, Sendable {
        case terminal, review, research, release
        public var id: Self { self }
    }

    public struct Portrait: Codable, Equatable, Sendable {
        public enum Shape: String, Codable, CaseIterable, Sendable {
            case square, circle, triangle, diamond, hexagon, arch, capsule, star
        }
        public enum Eyes: String, Codable, CaseIterable, Sendable {
            case loops, bars, dots, arcs
        }
        public enum Person: String, Codable, CaseIterable, Sendable {
            case wave, curls, cap, crop, bob, bun, beanie, beard
        }
        public enum Treatment: String, Sendable {
            case blueprint, wireframe, vortex, waveform, animal
            case sculpture, cartoon, pixel, pixelAnimal
            case xray, hologram, etching, xrayAnimal
            case cyborg, machine, hybrid

            public static func choices(for layout: WorkspaceLayout) -> [Self] {
                switch layout {
                case .workstation: [.blueprint, .wireframe, .vortex, .waveform, .animal]
                case .silo: [.sculpture, .cartoon, .pixel, .animal, .pixelAnimal]
                case .severance: [.xray, .hologram, .etching, .animal, .xrayAnimal]
                case .roadster: [.cyborg, .hologram, .machine, .animal, .hybrid]
                }
            }

            public var isAnimal: Bool {
                switch self {
                case .animal, .pixelAnimal, .xrayAnimal, .hybrid: true
                default: false
                }
            }

            public var rotates: Bool {
                switch self {
                case .wireframe, .vortex, .waveform, .sculpture, .xray, .hologram, .cyborg, .machine: true
                default: false
                }
            }
        }

        // Keep one choice per layout. Unknown names in a newer profile can safely fall back.
        private var treatments: [String: String]?

        public func treatment(for layout: WorkspaceLayout) -> Treatment {
            if let name = treatments?[layout.rawValue], let choice = Treatment(rawValue: name),
               choice.isAnimal == (person == nil), Treatment.choices(for: layout).contains(choice) {
                return choice
            }
            if person == nil { return .animal }
            switch layout {
            case .workstation: return .blueprint
            case .silo: return .cartoon
            case .severance: return .etching
            case .roadster: return .cyborg
            }
        }

        public mutating func select(_ treatment: Treatment, for layout: WorkspaceLayout, preferredPerson: Person = .wave) {
            guard Treatment.choices(for: layout).contains(treatment), self.treatment(for: layout) != treatment else { return }
            person = treatment.isAnimal ? nil : (person ?? preferredPerson)
            if treatments == nil { treatments = [:] }
            treatments?[layout.rawValue] = treatment.rawValue
        }

        /// Older installations can still draw the stored animal shape as a fallback.
        public var person: Person?
        public var shape: Shape
        public var eyes: Eyes
        /// A user-picked sRGB colour. When absent, follow the current theme.
        public var tint: String?
        public var blinks: Bool
        public init(shape: Shape = .square, eyes: Eyes = .loops, tint: String? = nil, blinks: Bool = true) {
            self.shape = shape
            self.eyes = eyes
            self.tint = tint
            self.blinks = blinks
        }
    }

    public struct Permissions: Codable, Equatable, Sendable {
        public var writeFolders: [String] = []
        public var shell = false
        public var network = false
        public var computerUse = false
        public var commit = false
        public var push = false

        public init() {}
    }

    public var id = UUID()
    public var name = ""
    public var platformID = "codex"
    public var model = ""
    public var role = ""
    public var avatar: Avatar = .terminal
    public var portrait: Portrait?
    public var displayedPortrait: Portrait {
        if let portrait { return portrait }
        switch avatar {
        case .terminal: return Portrait()
        case .review: return Portrait(shape: .diamond, eyes: .bars)
        case .research: return Portrait(shape: .circle, eyes: .dots)
        case .release: return Portrait(shape: .triangle, eyes: .arcs)
        }
    }
    public var instructions = ""
    public var contextFiles: [String] = []
    public var permissions = Permissions()
    public var budgetPercent: Int?
    public var archivedAt: Date?

    public init() {}

    fileprivate func validated() throws -> Self {
        var profile = self
        if let tint = portrait?.tint {
            guard let hex = WorkspaceLook.normalizedHex(tint) else { throw AgentRoster.ValidationError.invalidProfile }
            profile.portrait?.tint = hex
        }
        profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.role = role.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields = [profile.name, profile.role, model, platformID]
        guard !profile.name.isEmpty, fields.allSatisfy({ field in
            field.utf8.count <= 128 && !field.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
                && SafetyGuards.redactSecrets(in: field) == field
        }), !platformID.isEmpty, platformID != "shell", instructions.utf8.count <= 32_768,
        !instructions.contains("\0"), budgetPercent.map({ (1...100).contains($0) }) != false else {
            throw AgentRoster.ValidationError.invalidProfile
        }
        guard contextFiles.count <= 40, permissions.writeFolders.count <= 40,
              (contextFiles + permissions.writeFolders).allSatisfy(Self.isProjectPath) else {
            throw AgentRoster.ValidationError.invalidPath
        }
        guard SafetyGuards.redactSecrets(in: instructions) == instructions else {
            throw AgentRoster.ValidationError.containsSecret
        }
        return profile
    }

    private static func isProjectPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, path.utf8.count <= 1024, !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              parts.allSatisfy({ !$0.isEmpty && $0 != ".." && $0 != "." }) else { return false }
        return ProjectHandoff.isAllowed(URL(fileURLWithPath: "/" + path))
    }
}

public struct AgentRoster: Codable, Equatable, Sendable {
    public private(set) var profiles: [AgentProfile] = []

    public init() {}

    @discardableResult
    public mutating func save(_ draft: AgentProfile) throws -> AgentProfile {
        let profile = try draft.validated()
        guard !profiles.contains(where: {
            $0.id != profile.id && $0.name.caseInsensitiveCompare(profile.name) == .orderedSame
        }) else { throw ValidationError.nameInUse }
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        return profile
    }

    public mutating func archive(_ id: UUID, archived: Bool, now: Date = .now) {
        if let offset = profiles.firstIndex(where: { $0.id == id }) { profiles[offset].archivedAt = archived ? now : nil }
    }

    public mutating func duplicate(_ id: UUID) throws -> AgentProfile? {
        guard var copy = profiles.first(where: { $0.id == id }) else { return nil }
        copy.id = UUID()
        copy.archivedAt = nil
        let base = String(decoding: copy.name.utf8.prefix(100), as: UTF8.self) + " Copy"
        copy.name = base
        var count = 2
        while profiles.contains(where: { $0.name.caseInsensitiveCompare(copy.name) == .orderedSame }) {
            copy.name = "\(base) \(count)"
            count += 1
        }
        return try save(copy)
    }

    public static func read(from url: URL) throws -> Self {
        let roster = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard Set(roster.profiles.map(\.id)).count == roster.profiles.count,
              Set(roster.profiles.map { $0.name.lowercased() }).count == roster.profiles.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        _ = try roster.profiles.map { try $0.validated() }
        return roster
    }

    public func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public enum ValidationError: LocalizedError {
        case invalidProfile, nameInUse, invalidPath, containsSecret
        public var errorDescription: String? {
            switch self {
            case .invalidProfile: "Check the agent name, platform, and budget."
            case .nameInUse: "An agent already has that name."
            case .invalidPath: "Use project-relative paths for context files and writable folders."
            case .containsSecret: "Keep credentials out of agent instructions."
            }
        }
    }
}
