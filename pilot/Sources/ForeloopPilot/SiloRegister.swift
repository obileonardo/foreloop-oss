import AppKit
import ForeloopCore
import SwiftUI

// One Silo layout coordinator and shared surface dress (D-037, D-058):
// Inset CRT glass inside a dark green console housing, drive header block, session field row, Citadel bracketed Space
// cells, framed terminal beside a collapsible right Instruments column, and a slim three-plate footer bar.
// Zero rasterization on text containers: all typography renders natively as crisp vector CoreText.

struct SiloLayout: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let width: CGFloat

    var body: some View {
        SiloWindowHost(model: model, space: model.activeSpace, style: style, width: width)
            // A new Space reads its own branch from the start. Switching is instant: nothing here animates.
            .id(model.activeSpaceID)
    }
}

private struct SiloWindowHost: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let width: CGFloat

    @State private var branch: String?
    @State private var branchPlace: SiloSessionPlace?

    var body: some View {
        let theme = style.siloTheme
        let colors = SiloColors(theme)
        let compact = SiloGrid.isCompact(width: width)
        let glassRadius = CGFloat(SiloGrid.glassCornerRadius(compact: compact))
        let place = SiloSessionPlace(space: space, projectPath: model.activeProjectPath)
        let reading = branchPlace == place ? branch : nil

        SiloOneWindow(model: model, space: space, style: style, width: width, branch: reading, place: place)
            .foregroundStyle(colors.ink)
            .environment(\.siloTheme, theme)
            .padding(SiloGrid.glassPadding)
            .background { SiloCRTGlass(theme: theme, cornerRadius: glassRadius) }
            .clipShape(RoundedRectangle(cornerRadius: glassRadius, style: .continuous))
            .anchorPreference(key: SiloGlassKey.self, value: .bounds) { $0 }
            .padding(.horizontal, SiloGrid.margin)
            .padding(.top, Gap.tight)
            .padding(.bottom, SiloGrid.margin)
            .task(id: place) { await readBranch(at: place) }
    }

    private func readBranch(at place: SiloSessionPlace) async {
        while !Task.isCancelled {
            let name = await Task.detached(priority: .utility) {
                TerminalBranch.head(in: place.current, launchedIn: place.launch).flatMap(TerminalBranch.read)
            }.value
            guard !Task.isCancelled else { return }
            if branchPlace != place { branchPlace = place }
            if branch != name { branch = name }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

/// One Silo screen composition inside the inset CRT glass (D-058).
private struct SiloOneWindow: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let width: CGFloat
    let branch: String?
    let place: SiloSessionPlace

    private var showsInstruments: Bool { model.showSidebar }

    var body: some View {
        let compact = SiloGrid.isCompact(width: width)
        let gap = SiloGrid.columnGap(compact: compact)
        let instrumentsWidth = SiloGrid.instrumentsWidth(windowWidth: width)

        VStack(spacing: SiloGrid.rowGap) {
            SiloHeaderBlock(model: model, space: space, branch: branch, place: place, compact: compact)
                .frame(height: SiloGrid.registerHeight(compact: compact))

            VStack(spacing: SiloGrid.rowGap) {
            SiloSpaceBar(model: model, compact: compact)

            HStack(alignment: .top, spacing: gap) {
                SiloTerminalPane(model: model, space: space, style: style, compact: compact)
                if showsInstruments {
                    SiloInstruments(model: model, space: space, compact: compact)
                        .frame(width: instrumentsWidth)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            SiloFooters(model: model, space: space, branch: branch, place: place,
                        instrumentsWidth: instrumentsWidth, gap: gap, compact: compact,
                        showsInstruments: showsInstruments)
            }
            .pageSlot(covered: model.page != nil)
        }
    }
}

/// Silo's sizes the window asks for.
enum SiloMetrics {
    static func titleBarHeight(compact: Bool, theme: SiloTheme = .relicRegister) -> CGFloat {
        SiloGrid.titleBarHeight(lightsCentre: WindowLights.centre(compact: compact), compact: compact, theme: theme)
    }

    static func panelInsets(_ edge: Edge, height: CGFloat) -> EdgeInsets {
        EdgeInsets(top: Gap.tight, leading: SiloGrid.margin, bottom: SiloGrid.margin, trailing: SiloGrid.margin)
    }
}

// MARK: - The dress (mint and sage phosphor across every Silo surface)

struct SiloBackdrop: View {
    let style: WorkspaceStyle
    var body: some View {
        let colors = SiloColors(style.siloTheme)
        LinearGradient(colors: [colors.housingTop, colors.housingBottom], startPoint: .top, endPoint: .bottom)
            .accessibilityHidden(true)
    }
}

struct SiloDrawsOwnFrame: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

