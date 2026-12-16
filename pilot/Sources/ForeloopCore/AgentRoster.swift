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
        /// Set once a layout's style is chosen. Portraits saved before this were an animal in every layout or in none,
        /// by whether they had a person, so they ignore the other kind of style.
        private var separateLayouts: Bool?

        public func treatment(for layout: WorkspaceLayout) -> Treatment {
            if let name = treatments?[layout.rawValue], let choice = Treatment(rawValue: name),
               Treatment.choices(for: layout).contains(choice),
               choice.isAnimal == (person == nil) || (separateLayouts == true && choice.isAnimal) {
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

        public mutating func select(_ treatment: Treatment, for layout: WorkspaceLayout) {
            guard Treatment.choices(for: layout).contains(treatment), self.treatment(for: layout) != treatment else { return }
            // Write down what every layout shows now, so the change stays in this one.
            treatments = Dictionary(uniqueKeysWithValues: WorkspaceLayout.allCases.map { ($0.rawValue, self.treatment(for: $0).rawValue) })
            treatments?[layout.rawValue] = treatment.rawValue
            separateLayouts = true
            if !treatment.isAnimal, person == nil { person = .wave }
        }

        /// The portrait one layout draws: with a person, or with an animal and no person.
        public func shown(in layout: WorkspaceLayout) -> Self {
            var portrait = self
            if treatment(for: layout).isAnimal { portrait.person = nil }
            return portrait
        }

        /// The chosen colour, moved only as far as it takes to be seen on its plate. Black on black and white on white
        /// would otherwise leave an empty one. Dark colours are brought up together, so black stays darker than grey and
        /// navy stays blue; light colours come down together on a light ground.
        public func visibleTint(onDark dark: Bool) -> String? {
            guard let tint else { return nil }
            func lightness(_ hex: String) -> Double? {
                ContrastChecker.relativeLuminance(hex: hex).map { $0 <= 0.008856 ? $0 * 903.3 : 116 * cbrt($0) - 16 }
            }
            guard let rgb = ContrastChecker.rgbComponents(from: tint), let light = lightness(tint) else { return tint }
            let target = dark ? (light < 62 ? 45 + light * 17 / 62 : light) : (light > 60 ? 60 + (light - 60) * 12 / 40 : light)
            guard abs(target - light) > 0.5 else { return tint }
            // Brighten the colour itself first. White is only needed once the colour is as bright as it goes.
            let peak = max(rgb.r, rgb.g, rgb.b)
            let vivid = peak < 0.02 ? "#FFFFFF" : String(format: "#%02X%02X%02X", Int(rgb.r / peak * 255 + 0.5), Int(rgb.g / peak * 255 + 0.5), Int(rgb.b / peak * 255 + 0.5))
            var from = tint
            for goal in dark ? [vivid, "#FFFFFF"] : ["#000000"] {
                for step in 1...100 {
                    guard let hex = ControlPanelTones.mix(goal, over: from, opacity: Double(step) / 100), let now = lightness(hex) else { return tint }
                    if dark ? now >= target : now <= target { return hex }
                }
                from = goal
            }
            return tint
        }

        /// The person with their hair, kept while a layout shows an animal. Nil until a person is chosen.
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

    static let longest = 128

    /// Which of these project files are not in `project`. An agent works in any project, so a file that is missing from
    /// this one is worth a warning and not a refusal.
    public static func missing(_ paths: [String], in project: URL) -> [String] {
        paths.filter { !$0.isEmpty && !FileManager.default.fileExists(atPath: project.appendingPathComponent($0).path) }
    }

    fileprivate func validated() throws -> Self {
        var profile = self
        if let tint = portrait?.tint {
            guard let hex = WorkspaceLook.normalizedHex(tint) else { throw AgentRoster.ValidationError.invalidProfile }
            profile.portrait?.tint = hex
        }
        profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.role = role.trimmingCharacters(in: .whitespacesAndNewlines)
        // Counted in letters, so the limit is the same in every script.
        guard profile.name.count <= Self.longest else { throw AgentRoster.ValidationError.nameTooLong }
        guard profile.role.count <= Self.longest else { throw AgentRoster.ValidationError.roleTooLong }
        let fields = [profile.name, profile.role, model, platformID]
        guard !profile.name.isEmpty, fields.allSatisfy({ field in
            field.count <= Self.longest && field.utf8.count <= 2048 && !field.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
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
    /// A saved entry that cannot be used. It goes back to its place in the file, so nothing in it is lost.
    public struct Damaged: Equatable, Sendable {
        public let name: String
        let index: Int
        let entry: Data
    }

    public private(set) var profiles: [AgentProfile] = []
    public private(set) var damaged: [Damaged] = []

    private enum CodingKeys: CodingKey { case profiles }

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
        let base = copy.name.prefix(100) + " Copy"
        copy.name = String(base)
        var count = 2
        while profiles.contains(where: { $0.name.caseInsensitiveCompare(copy.name) == .orderedSame }) {
            copy.name = "\(base) \(count)"
            count += 1
        }
        return try save(copy)
    }

    /// Reads each agent by itself, so one that cannot be used does not hide the others.
    public static func read(from url: URL) throws -> Self {
        guard let file = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
              let entries = file["profiles"] as? [Any] else { throw CocoaError(.fileReadCorruptFile) }
        var roster = Self()
        for (index, entry) in entries.enumerated() {
            let data = try JSONSerialization.data(withJSONObject: entry, options: [.fragmentsAllowed, .sortedKeys])
            if let profile = try? JSONDecoder().decode(AgentProfile.self, from: data),
               !roster.profiles.contains(where: { $0.id == profile.id }), (try? profile.validated()) != nil,
               !roster.profiles.contains(where: { $0.name.caseInsensitiveCompare(profile.name) == .orderedSame }) {
                roster.profiles.append(profile)
            } else {
                let name = ((entry as? [String: Any])?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                roster.damaged.append(Damaged(name: name.isEmpty ? "#\(index + 1)" : String(name.prefix(40)), index: index, entry: data))
            }
        }
        return roster
    }

    public func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        var data = try encoder.encode(self)
        if !damaged.isEmpty, var file = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           var entries = file["profiles"] as? [Any] {
            for item in damaged {
                entries.insert(try JSONSerialization.jsonObject(with: item.entry, options: .fragmentsAllowed), at: min(item.index, entries.count))
            }
            file["profiles"] = entries
            data = try JSONSerialization.data(withJSONObject: file, options: [.sortedKeys, .prettyPrinted])
        }
        try data.write(to: url, options: .atomic)
    }

    public enum ValidationError: LocalizedError {
        case invalidProfile, nameTooLong, roleTooLong, nameInUse, invalidPath, containsSecret
        public var errorDescription: String? {
            switch self {
            case .invalidProfile: "Check the agent name, platform, and budget."
            case .nameTooLong: "That name is too long. Use up to 128 letters."
            case .roleTooLong: "That role is too long. Use up to 128 letters."
            case .nameInUse: "An agent already has that name."
            case .invalidPath: "Use project-relative paths for context files and writable folders."
            case .containsSecret: "Keep credentials out of agent instructions."
            }
        }
    }
}
