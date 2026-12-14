import Foundation

/// A planning estimate for selected files. Live provider usage is measured separately.
public struct ProjectContextCost: Equatable, Sendable {
    public let fileCount: Int
    public let omitted: [String]
    public let byteCount: Int

    public init(project: RegisteredProject, paths: [String]) throws {
        let packet = try ProjectHandoff.prepare(project: project, from: "", to: "", paths: paths,
                                                branch: nil, workingTree: nil, notes: "")
        fileCount = packet.sources.count
        omitted = packet.omitted
        byteCount = packet.fileContext.utf8.count
    }

    public var estimatedTokens: Int { (byteCount + 3) / 4 }

    public func share(of window: Int?) -> Double? {
        guard let window, window > 0 else { return nil }
        return Double(estimatedTokens) / Double(window)
    }
}
