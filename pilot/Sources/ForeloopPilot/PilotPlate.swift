import ForeloopCore
import SwiftUI

/// One straight cut carries through the window, message, menu and action keys.
struct PilotPlate: InsettableShape {
    var cut: CGFloat = 8
    var shoulder = false
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> PilotPlate {
        var plate = self
        plate.inset += amount
        return plate
    }

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        let c = min(cut, rect.height * 0.34, rect.width * 0.23)
        let top = shoulder ? c : 0
        var p = Path()
        p.move(to: rect.origin)
        p.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + top))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct PilotLiveEdge: View {
    let style: WorkspaceStyle
    var body: some View {
        GeometryReader { proxy in
            let h = min(94, proxy.size.height * 0.34)
            Path { p in
                p.move(to: CGPoint(x: 0, y: 5))
                p.addLine(to: CGPoint(x: 6, y: 0))
                p.addLine(to: CGPoint(x: 6, y: h - 5))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }
            .fill(style.signal)
            .offset(x: proxy.size.width - 6, y: (proxy.size.height - h) * 0.46)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct PilotMenuKey: ViewModifier {
    let style: WorkspaceStyle
    let selected: Bool
    @State private var hovered = false

    @ViewBuilder func body(content: Content) -> some View {
        if style.chrome == .pilotHUD {
            let ink = selected ? style.accentInk : style.signal
            content
                .background {
                    HStack(spacing: 3) {
                        PilotPlate(cut: 5, shoulder: true)
                            .fill(style.signal.opacity(selected ? 1 : hovered ? 0.28 : 0.13))
                            .frame(width: 32)
                        PilotPlate(cut: 9)
                            .fill(style.signal.opacity(selected ? 1 : hovered ? 0.19 : 0.066))
                            .overlay {
                                PilotPlate(cut: 9)
                                    .stroke(style.signal.opacity(selected || hovered ? 1 : 0.36), lineWidth: 1)
                            }
                    }
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 2) {
                        Rectangle().frame(width: 12)
                        Rectangle().frame(width: 5)
                    }
                    .frame(height: 1)
                    .foregroundStyle(ink.opacity(0.62))
                    .padding(.leading, 43).padding(.bottom, 4)
                    .allowsHitTesting(false)
                }
                .onHover { hovered = $0 }
        } else {
            content
        }
    }
}

struct PilotRegisterCard: ViewModifier {
    var surface = SurfaceLight()
    let style: WorkspaceStyle
    var selected = false
    @State private var hovered = false

    @ViewBuilder func body(content: Content) -> some View {
        if style.chrome == .pilotHUD {
            let plate = PilotPlate(cut: 11, shoulder: true)
            content
                .background {
                    if surface.applies(to: style) {
                        surface.face(style, raised: selected || hovered).background(style.plate)
                    } else {
                        LinearGradient(colors: [style.signal.opacity(selected ? 0.21 : hovered ? 0.13 : 0.075),
                                                style.terminal], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .clipShape(plate)
                .overlay {
                    if surface.applies(to: style) {
                        plate.stroke(surface.edge(style, active: selected || hovered), lineWidth: LineWeight.rule)
                            .allowsHitTesting(false)
                    } else {
                        plate.stroke(style.signal.opacity(selected || hovered ? 0.94 : 0.5), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    if selected || hovered { PilotLiveEdge(style: style) }
                }
                .onHover { hovered = $0 }
        } else {
            content
        }
    }
}

struct PilotSignalBars: View {
    let style: WorkspaceStyle
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<8) { i in
                Rectangle().fill(style.signal.opacity(i % 3 == 0 ? 0.52 : 1))
                    .frame(width: i == 4 || i == 7 ? 4 : 1)
            }
        }
        .accessibilityHidden(true)
    }
}
