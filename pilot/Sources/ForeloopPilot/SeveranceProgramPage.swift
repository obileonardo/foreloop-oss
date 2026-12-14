import ForeloopCore
import SwiftUI

private struct SeveranceProgramStrength: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct SeveranceProgramRefresh: EnvironmentKey {
    static let defaultValue = false
}

private struct SeveranceProgramSize: EnvironmentKey {
    static let defaultValue: CGSize? = nil
}

extension EnvironmentValues {
    var severanceProgramSize: CGSize? {
        get { self[SeveranceProgramSize.self] }
        set { self[SeveranceProgramSize.self] = newValue }
    }

    var severanceProgramStrength: CGFloat {
        get { self[SeveranceProgramStrength.self] }
        set { self[SeveranceProgramStrength.self] = newValue }
    }

    fileprivate var severanceProgramRefresh: Bool {
        get { self[SeveranceProgramRefresh.self] }
        set { self[SeveranceProgramRefresh.self] = newValue }
    }
}

/// Applied to the working area of the existing tube. Focus and Quick Terminal supply their own glass here.
struct SeveranceProgramSurface: ViewModifier {
    @ObservedObject var model: PilotModel
    let needsGlass: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.modifier(SeveranceProgramOptics(glow: model.severanceGlowPercent, increasedContrast: contrast == .increased,
                                                reduceTransparency: reduceTransparency, reduceMotion: reduceMotion, needsGlass: needsGlass))
    }
}

/// The same renderer serves the workspace, Quick Terminal and the native display-accommodation check.
struct SeveranceProgramOptics: ViewModifier {
    let glow: Int
    let increasedContrast: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let needsGlass: Bool

    func body(content: Content) -> some View {
        let strength = SeverancePalette.glowStrength(percent: glow, increasedContrast: increasedContrast, reduceTransparency: reduceTransparency)
        content
            .background { if needsGlass { CRTGlass(strength: strength) } }
            .overlay { if strength > 0 { SeveranceProgramRaster(strength: strength) } }
            .environment(\.severanceProgramStrength, strength)
            .environment(\.severanceProgramRefresh, !reduceMotion && strength > 0)
    }
}

/// The monitor's central working area, between the same bowed rules that surround the live terminal.
/// Oversized forms scroll inside the aperture. Small prompts keep their natural size and both actions in view.
struct SeveranceProgramPage<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.severanceProgramStrength) private var strength
    @Environment(\.severanceProgramRefresh) private var refresh

    var body: some View {
        GeometryReader { geometry in
            ScrollView([.horizontal, .vertical]) {
                content
                    .environment(\.severanceProgramSize, CGSize(width: geometry.size.width - 8, height: geometry.size.height - 8))
                    .padding(4)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .overlay {
                if refresh {
                    SeveranceRasterSweep(strength: strength)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// One low-luminance refresh pass on a newly opened page. It ends in 340 ms and has no repeating timer.
private struct SeveranceRasterSweep: View {
    let strength: CGFloat
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height * 0.09
            LinearGradient(colors: [.clear, Color(hex: SeverancePalette.bloom).opacity(0.052 * strength), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: height)
                .offset(y: -height + progress * (geometry.size.height + height))
        }
        .clipped()
        .onAppear { withAnimation(.linear(duration: 0.34)) { progress = 1 } }
    }
}

/// A stationary raster across both the lit type and its controls. Geometry and input remain pixel-stable.
struct SeveranceProgramRaster: View {
    let strength: CGFloat

    var body: some View {
        Canvas { context, size in
            var rows = Path()
            for y in stride(from: CGFloat.zero, to: size.height, by: 3) {
                rows.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
            }
            context.fill(rows, with: .color(.black.opacity(0.09 * strength)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
