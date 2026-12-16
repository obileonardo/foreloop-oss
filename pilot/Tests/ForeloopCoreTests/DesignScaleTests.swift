import Foundation
import Testing
@testable import ForeloopCore

/// The scales hold together, and views stay on them.
struct DesignScaleTests {
    private static let scales = WorkspaceLayout.allCases.flatMap { [DesignScale.scale(for: $0), DesignScale.scale(for: $0, compact: true)] }

    @Test(arguments: scales) func `spacing is seven ascending steps on a 4 point grid`(scale: DesignScale) {
        let steps = scale.gaps.steps
        #expect(steps.count == 7)
        #expect(steps == steps.sorted())
        #expect(steps.dropFirst().allSatisfy { $0.truncatingRemainder(dividingBy: 4) == 0 })
        #expect(steps.first == 2)
        for length in [scale.grid.gutter, scale.grid.sideList, scale.grid.content, scale.grid.card,
                       scale.grid.confirm, scale.grid.form, scale.grid.sheet, scale.grid.editor] {
            #expect(length.truncatingRemainder(dividingBy: 4) == 0)
        }
    }

    @Test(arguments: scales) func `type is at most seven sizes and none is under 11 points`(scale: DesignScale) {
        #expect(scale.typeSizes.count <= 7)
        #expect(scale.typeSizes == scale.typeSizes.sorted())
        #expect(scale.typeSizes.allSatisfy { $0 >= 11 && $0 == $0.rounded() })
    }

    @Test(arguments: WorkspaceLayout.allCases) func `the compact grid never takes more room`(layout: WorkspaceLayout) {
        let wide = DesignScale.scale(for: layout), compact = DesignScale.scale(for: layout, compact: true)
        #expect(zip(compact.gaps.steps, wide.gaps.steps).allSatisfy { $0 <= $1 })
        #expect(compact.grid.sideList <= wide.grid.sideList && compact.grid.gutter <= wide.grid.gutter)
        #expect(compact.typeSizes == wide.typeSizes)
        #expect(DesignScale.isCompact(width: 1024) && !DesignScale.isCompact(width: 1440))
    }

    @Test func `heights strokes light and motion stay short lists`() {
        #expect(Height.steps == Height.steps.sorted() && Height.steps.allSatisfy { $0.truncatingRemainder(dividingBy: 4) == 0 })
        // Apple's floor for a Mac control is 20 points and its default 28.
        #expect(Height.small >= 20 && Height.control == 28)
        #expect(LineWeight.steps.count <= 5 && Light.steps.count <= 8 && Tracking.steps.count <= 3 && MotionStep.steps.count <= 5)
    }

    @Test func `pixel glyphs only use sizes they are sharp at`() {
        #expect(Set(DesignScale.severance.glyphs.steps).isSubset(of: [16, 32]))
    }

    private struct Ground: CustomTestStringConvertible {
        let name: String, tones: SurfaceTones, secondary: String, base: String
        var testDescription: String { name }
    }

    private static let grounds = [
        Ground(name: "Severance", tones: .severance, secondary: SeverancePalette.secondary, base: SeverancePalette.glassEdge),
        Ground(name: "Silo", tones: .silo, secondary: SiloPalette.dim, base: SiloPalette.ground),
        Ground(name: "Roadster", tones: .roadster, secondary: PilotTones.roadster.secondary, base: PilotTones.roadster.ground),
        Ground(name: "Midnight Glass", tones: .midnight, secondary: "#9BA3B4", base: "#101114"),
        Ground(name: "Paper Studio", tones: .paper, secondary: "#555B68", base: "#F6F7F9"),
        Ground(name: "Mono Grid", tones: .mono, secondary: "#B6B8BE", base: "#050507"),
    ]

    @Test(arguments: grounds) private func `every text step reads at 4.5 to 1`(ground: Ground) throws {
        func ratio(_ ink: String, _ under: String) throws -> Double {
            try #require(ContrastChecker.contrastRatio(foregroundHex: ink, backgroundHex: under))
        }
        // The brightest glass is the terminal's own; its dimmest label is the tertiary step.
        #expect(try ratio(ground.tones.tertiary, ground.tones.brightestGround) >= 4.5)
        #expect(try ratio(ground.tones.tertiary, ground.tones.plate) >= 4.5)
        #expect(try ratio(ground.tones.disabled, ground.base) >= 4.5)
        #expect(try ratio(ground.secondary, ground.tones.selectTint) >= 4.5)
        // The frame rule is an edge people rely on; the quiet rule only helps the eye along.
        #expect(try ratio(ground.tones.frameRule, ground.base) >= 3)
        #expect(try ratio(ground.tones.quietRule, ground.base) < ratio(ground.tones.frameRule, ground.base))
    }
}
