import ForeloopCore
import SwiftUI

struct TerminalSessionBar: View {
    @ObservedObject var space: SpaceRuntime
    let projectPath: String
    let style: WorkspaceStyle

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var branch: String?
    @State private var branchDirectory: BranchDirectory?
    @State private var confirmsOpen = false

    private struct BranchDirectory: Equatable {
        let current: String
        let launch: String
    }

    private var reportedPath: String? {
        guard let path = space.reportedDirectory, path.hasPrefix("/"),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return path
    }

    private var directory: BranchDirectory {
        let launch = space.sessionDirectory ?? projectPath
        return BranchDirectory(current: reportedPath ?? launch, launch: launch)
    }

    private var displayedPath: String {
        let current = URL(fileURLWithPath: directory.current).pathComponents
        let root = URL(fileURLWithPath: directory.launch).deletingLastPathComponent().pathComponents
        if current.count > root.count, current.starts(with: root) {
            return current.dropFirst(root.count).joined(separator: "/")
        }
        return (directory.current as NSString).abbreviatingWithTildeInPath
    }

    var body: some View {
        let reading = branchDirectory == directory ? branch : nil
        header(reading: reading)
        .task(id: directory) { await readBranch(for: directory) }
        .onChange(of: space.terminalStatus) { _, current in
            confirmsOpen = !reduceMotion && current == .open
        }
        .onChange(of: reduceMotion) { _, enabled in
            if enabled { confirmsOpen = false }
        }
        .task(id: confirmsOpen) {
            guard confirmsOpen else { return }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { confirmsOpen = false }
        }
    }

    @ViewBuilder
    private func header(reading: String?) -> some View {
        switch style.layout {
        case .workstation:
            HStack(spacing: 9) {
                SpaceMark(spaceID: space.id, size: 21, iconStyle: style.look.icons)
                    .foregroundStyle(style.drawingSurface)
                    .frame(width: 46, height: 38)
                    .background(alignment: .leading) {
                        SessionIndexCut().fill(style.mist)
                    }
                    .overlay { SessionIndexCut().stroke(style.bracket.opacity(0.65), lineWidth: 1) }
                    .accessibilityHidden(true)

                Text(space.definition.name)
                    .font(style.uiFont(size: 19, weight: .semibold))
                    .tracking(-0.55)
                    .foregroundStyle(style.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .truncationMode(.middle)
                    .layoutPriority(0.5)
                    .help(space.definition.name)
                    .accessibilityAddTraits(.isHeader)
                Rectangle().fill(style.bracket).frame(width: 1, height: 18)
                    .accessibilityHidden(true)
                Text(verbatim: displayedPath)
                    .font(style.monoFont(size: 12, weight: .medium))
                    .foregroundStyle(style.mist)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help([directory.current, reading].compactMap { $0 }.joined(separator: " · "))
                    .accessibilityLabel("Working directory")
                    .accessibilityValue(displayedPath)
                Spacer(minLength: 4)
                if let tab = space.activeTab, tab.layout.paneIDs.count > 1 {
                    PaneDiagram(tab: tab, style: style)
                        .frame(width: 26, height: 16)
                        .help("Focused pane")
                        .accessibilityHidden(true)
                }
                HStack(spacing: 6) {
                    Rectangle().fill(confirmsOpen ? style.focus : style.drawingStamp)
                        .frame(width: 5, height: 5)
                    Text(InterfaceLanguage.text(space.terminalStatus.label))
                        .textCase(.uppercase)
                        .font(style.monoFont(size: 11, weight: .semibold))
                        .foregroundStyle(style.mist)
                }
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Status")
                .accessibilityValue(space.terminalStatus.label)
            }
            .padding(.leading, 1)
            .padding(.trailing, 14)
            .frame(height: 40)
            .background(style.panelFill)
        case .severance, .silo, .roadster:
            // Severance: the centred coordinates line under the screen's bins, path then branch. Silo and Roadster
            // draw their own sessions (`SiloSession.swift`, `PilotBands.swift`) and never show this bar.
            // The screen sets the font and ink; the Space name and status sit in its framed header.
            HStack(spacing: 14) {
                Text(displayedPath)
                    .truncationMode(.middle)
                    .help(directory.current)
                    .accessibilityLabel(reportedPath == nil ? InterfaceLanguage.text("Launch path") : InterfaceLanguage.text("Path"))
                    .accessibilityValue(displayedPath)
                if let reading {
                    Text(":").accessibilityHidden(true)
                    Text(reading)
                        .accessibilityLabel(InterfaceLanguage.text("Branch"))
                        .accessibilityValue(reading)
                }
            }
            .lineLimit(1)
        }
    }

    private func readBranch(for directory: BranchDirectory) async {
        while !Task.isCancelled {
            let name = await Task.detached(priority: .utility) {
                TerminalBranch.head(in: directory.current, launchedIn: directory.launch).flatMap(TerminalBranch.read)
            }.value
            guard !Task.isCancelled else { return }
            if branchDirectory != directory { branchDirectory = directory }
            if branch != name { branch = name }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

/// The diagonal index cut separates the Space mark from its session name.
private struct SessionIndexCut: Shape {
    func path(in bounds: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: bounds.minX, y: bounds.minY))
        path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY))
        path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - 8))
        path.addLine(to: CGPoint(x: bounds.maxX - 8, y: bounds.maxY))
        path.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY))
        path.closeSubpath()
        return path
    }
}

/// The same split tree that places the terminal panes identifies the one the rulers measure.
private struct PaneDiagram: View {
    let tab: TerminalTab
    let style: WorkspaceStyle

    var body: some View {
        Canvas { context, size in
            var frames: [UUID: CGRect] = [:]
            tab.layout.place(in: CGRect(origin: .zero, size: size), frames: &frames)
            for (identifier, rect) in frames where rect.width >= 2 && rect.height >= 2 {
                let plate = Path(rect.insetBy(dx: 0.5, dy: 0.5))
                if identifier == tab.selectedPaneID {
                    context.fill(plate, with: .color(style.mist))
                } else {
                    context.stroke(plate, with: .color(style.bracket), lineWidth: 1)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
