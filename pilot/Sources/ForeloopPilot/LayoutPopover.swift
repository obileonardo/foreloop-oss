import ForeloopCore
import SwiftUI

struct LayoutAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

/// One pointer shield for the entire window, even when the list sits below the CRT rim.
struct LayoutPopoverHost: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let anchor: CGRect
    let size: CGSize
    let titleHeight: CGFloat

    var body: some View {
        let width: CGFloat = style.layout == .roadster ? 224 : 262
        let inset: CGFloat = style.onCRT ? 76 : 12
        let left = min(max(inset, anchor.minX), size.width - width - inset)
        let top = style.onCRT ? titleHeight + 39 : max(titleHeight + 2, anchor.maxY + 6)
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .accessibilityHidden(true)
            Group {
                if style.layout == .roadster {
                    PilotLayoutPopover(model: model, style: style)
                } else if style.onCRT {
                    LayoutList(model: model, style: style)
                        .modifier(SeveranceProgramSurface(model: model, needsGlass: false))
                } else {
                    LayoutList(model: model, style: style)
                }
            }
            .frame(width: width)
            .arrives(.menu(UnitPoint(x: min(1, max(0, (anchor.midX - left) / width)), y: 0)))
            .background {
                PickerBackdrop(placement: .behindLayoutList) {
                    guard model.showLayoutPopover else { return }
                    InterfaceSounds.shared.play(.dismissPicker)
                    model.showLayoutPopover = false
                }
                .accessibilityHidden(true)
            }
            .offset(x: left, y: top)
            .accessibilityAddTraits(.isModal)
        }
    }
}

/// Workstation uses a drawing plate. Severance uses the title band and optics of a dossier.
private struct LayoutList: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @FocusState private var cursor: WorkspaceLayout?
    @State private var hovered: WorkspaceLayout?
    @Environment(\.colorSchemeContrast) private var contrast
    private var crt: Bool { style.onCRT }
    private var accent: Color { crt ? SeveranceDossierPalette.ink : style.drawingStamp }
    private var panel: Color { crt ? SeveranceDossierPalette.body : style.sidebar }
    private var rule: Color { crt ? SeveranceDossierPalette.titleBarEdge : style.bracket }

    var body: some View {
        let options = WorkspaceLayout.allCases
        let position = (options.firstIndex(of: model.workspaceLayout) ?? 0) + 1
        VStack(spacing: 0) {
            HStack(spacing: Gap.close) {
                CapsaGlyph(icon: .presets, style: style.look.icons, size: 15)
                Text(verbatim: InterfaceLanguage.text("Layout").uppercased())
                    .font(crt ? SeveranceFace.font(.text) : style.uiFont(.label, weight: .bold))
                    .tracking(Tracking.wide)
                Spacer()
                Text(verbatim: crt ? "FL-LYT / 0\(position)" : "0\(position) / 04")
                    .font(crt ? SeveranceFace.font(.label) : style.monoFont(.label, weight: .medium))
                    .foregroundStyle(style.secondary)
            }
            .padding(.horizontal, Gap.inside)
            .frame(height: 35)
            .foregroundStyle(style.ink)
            .background(crt ? SeveranceDossierPalette.titleBarActive : style.elevated)
            .accessibilityHidden(true)
            WorkspaceRule(.frame)
            VStack(spacing: Gap.tight) {
                ForEach(options) { layout in
                    row(layout)
                }
            }
            .padding(Gap.close)
        }
        .background {
            Rectangle().fill(panel)
                .castShadow(.menu, style)
        }
        .overlay {
            Rectangle().strokeBorder(crt ? SeveranceDossierPalette.frameActive : rule, lineWidth: LineWeight.rule)
                .allowsHitTesting(false)
        }
        .onAppear { cursor = model.workspaceLayout }
        .onMoveCommand { direction in
            guard direction == .down || direction == .up,
                  let index = options.firstIndex(of: cursor ?? model.workspaceLayout) else { return }
            cursor = options[(index + (direction == .up ? -1 : 1) + options.count) % options.count]
        }
        .onKeyPress(.return) {
            model.selectLayout(cursor ?? model.workspaceLayout)
            return .handled
        }
        .onExitCommand { model.showLayoutPopover = false }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InterfaceLanguage.text("Layout"))
    }

    private func row(_ layout: WorkspaceLayout) -> some View {
        let active = layout == model.workspaceLayout
        let ink = active ? (crt ? panel : style.rail) : style.ink
        return Button { model.selectLayout(layout) } label: {
            HStack(spacing: Gap.inside) {
                LayoutDrawing(layout: layout)
                    .stroke(ink, style: StrokeStyle(lineWidth: LineWeight.rule, lineJoin: .round))
                    .frame(width: 36, height: 23)
                    .accessibilityHidden(true)
                Text(verbatim: crt ? layout.name.uppercased() : layout.name)
                    .font(crt ? SeveranceFace.font(.title) : style.uiFont(.text, weight: .semibold))
                    .tracking(crt ? Tracking.caps : 0)
                Spacer()
                if active {
                    CapsaGlyph(icon: .done, style: style.look.icons, size: 15)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, Gap.inside)
            .frame(height: 45)
            .background(active ? accent : hovered == layout ? style.elevated : panel)
            .contentShape(Rectangle())
            .overlay {
                if cursor == layout {
                    Rectangle().inset(by: -2).strokeBorder(style.focus, lineWidth: LineWeight.strong)
                } else if !active {
                    Rectangle().strokeBorder(rule.opacity(contrast == .increased ? 1 : Light.half))
                }
            }
        }
        .buttonStyle(.plain)
        .focusable()
        .focusEffectDisabled()
        .focused($cursor, equals: layout)
        .onHover { over in hovered = over ? layout : hovered == layout ? nil : hovered }
        .accessibilityIdentifier("layout.option." + layout.rawValue)
        .accessibilityLabel(layout.name)
        .accessibilityValue(InterfaceLanguage.text(active ? "Active" : "Select"))
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }
}

/// A miniature of each workspace's defining geometry, drawn on a 36 by 23 pt grid.
private struct LayoutDrawing: Shape {
    let layout: WorkspaceLayout
    func path(in rect: CGRect) -> Path {
        var p = Path()
        func line(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) {
            p.move(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: u, y: v))
        }
        p.addRoundedRect(in: CGRect(x: 1, y: 1, width: 34, height: 21),
                         cornerSize: layout == .severance ? CGSize(width: 6, height: 6) : .zero)
        switch layout {
        case .workstation:
            line(26, 1, 26, 18)
            line(26, 7, 35, 7)
            line(1, 18, 35, 18)
            for x in [9, 18, 27] { line(CGFloat(x), 18, CGFloat(x), 22) }
        case .silo:
            line(1, 5, 35, 5)
            line(1, 9, 35, 9)
            for x in [9, 18, 27] { line(CGFloat(x), 5, CGFloat(x), 9) }
            line(29, 9, 29, 22)
        case .severance:
            line(5, 6, 31, 6)
            line(4, 15, 32, 15)
            for x in [6, 15, 24] { line(CGFloat(x), 18, CGFloat(x + 6), 18) }
        case .roadster:
            p.move(to: CGPoint(x: 2, y: 4))
            p.addQuadCurve(to: CGPoint(x: 34, y: 4), control: CGPoint(x: 18, y: 9))
            for y in [9, 12, 15] { line(3, CGFloat(y), 5, CGFloat(y)); line(31, CGFloat(y), 33, CGFloat(y)) }
            p.addRoundedRect(in: CGRect(x: 12, y: 16, width: 12, height: 4), cornerSize: CGSize(width: 2, height: 2))
        }
        return p.applying(CGAffineTransform(scaleX: rect.width / 36, y: rect.height / 23))
    }
}
