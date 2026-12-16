import Foundation

/// One layout's measurements. Every layout answers to the same names, so a view asks for `gaps.group` and never holds
/// a number. The values differ where the layout's own language does: Silo is a dense ruled register, Roadster an open
/// cockpit. Spacing sits on a 4 pt step, with one 2 pt step for the parts of a single mark.
public struct DesignScale: Sendable, Equatable {
    /// The space between things, the three steps that give a layout its own openness. The four smaller ones are the
    /// same in every layout and live in `Gap`, so seven steps in all, each a different size with one job.
    public struct Gaps: Sendable, Equatable {
        /// Between groups. The padding of a card, a side list and a panel.
        public let group: CGFloat
        /// Between the sections of a page. A dialog's padding.
        public let section: CGFloat
        /// The page margin: from the frame to the content.
        public let page: CGFloat

        public var steps: [CGFloat] { Gap.steps + [group, section, page] }
    }

    /// The page grid for one window size.
    public struct Grid: Sendable, Equatable {
        /// Between columns.
        public let gutter: CGFloat
        /// The side list on Agents, Channels, Work, Activity and Sessions.
        public let sideList: CGFloat
        /// The widest a form or a list grows before it centres.
        public let content: CGFloat
        /// A card in a row of cards.
        public let card: CGFloat
        /// The four dialog widths.
        public let confirm: CGFloat
        public let form: CGFloat
        public let sheet: CGFloat
        public let editor: CGFloat
    }

    /// Type sizes, named for their job. Six, far enough apart to read as different, and none under 11 pt.
    public enum TypeStep: String, CaseIterable, Sendable {
        /// The line under a name, field names, units, shortcuts, tags.
        case label
        /// Reading text, names in a list, controls, what a person types.
        case text
        /// A card's or a group's title.
        case title
        /// A page's or a dialog's title.
        case heading
        /// The one large name or number on a surface.
        case display
        /// A clock or a countdown.
        case hero
    }

    /// Icon sizes by role.
    public struct Glyphs: Sendable, Equatable {
        /// Beside small text: a chevron, a state mark.
        public let inline: CGFloat
        /// In a control.
        public let control: CGFloat
        /// In a page's or a panel's header.
        public let header: CGFloat
        /// An empty state or a dialog's symbol.
        public let feature: CGFloat

        public var steps: [CGFloat] { [inline, control, header, feature] }
    }

    public let layout: WorkspaceLayout
    public let compact: Bool
    public let gaps: Gaps
    public let grid: Grid
    public let glyphs: Glyphs
    private let type: [TypeStep: CGFloat]
    private let leading: [TypeStep: CGFloat]

    /// Below this width every layout uses its compact page grid. One threshold, so a resize changes everything at once.
    public static let compactBelow: CGFloat = 1200

    /// How far a scrolling list or page fades where more lies past its edge.
    public static let fade: CGFloat = 24

    public static func isCompact(width: CGFloat) -> Bool { width < compactBelow }

    public func size(_ step: TypeStep) -> CGFloat { type[step]! }
    /// Extra space between wrapped lines: tight for labels, open for reading text. Never the terminal's own rows.
    public func lineSpacing(_ step: TypeStep) -> CGFloat { leading[step]! }
    public var typeSizes: [CGFloat] { TypeStep.allCases.map(size) }

    public static func scale(for layout: WorkspaceLayout, compact: Bool = false) -> DesignScale {
        switch (layout, compact) {
        case (.workstation, false): workstation
        case (.workstation, true): workstationCompact
        case (.silo, false): silo
        case (.silo, true): siloCompact
        case (.severance, false): severance
        case (.severance, true): severanceCompact
        case (.roadster, false): roadster
        case (.roadster, true): roadsterCompact
        }
    }

    /// The drafting sheet: an even, measured grid.
    public static let workstation = DesignScale(
        .workstation, compact: false,
        gaps: Gaps(group: 16, section: 24, page: 32),
        gutter: 20, sideList: 248, content: 960)
    public static let workstationCompact = DesignScale(
        .workstation, compact: true,
        gaps: Gaps(group: 16, section: 20, page: 24),
        gutter: 16, sideList: 224, content: 960)

    /// The register: ruled cells that share their edges, so the steps between them are the smallest.
    public static let silo = DesignScale(
        .silo, compact: false,
        gaps: Gaps(group: 16, section: 20, page: 24),
        gutter: 8, sideList: 240, content: 960)
    public static let siloCompact = DesignScale(
        .silo, compact: true,
        gaps: Gaps(group: 16, section: 20, page: 24),
        gutter: 8, sideList: 216, content: 960)

    /// The tube: the glass bends, so the content keeps clear of its curve.
    public static let severance = DesignScale(
        .severance, compact: false,
        gaps: Gaps(group: 16, section: 24, page: 32),
        gutter: 20, sideList: 248, content: 960)
    public static let severanceCompact = DesignScale(
        .severance, compact: true,
        gaps: Gaps(group: 16, section: 20, page: 24),
        gutter: 16, sideList: 216, content: 960)

    /// The cockpit: a wide view with the instruments at its edges.
    public static let roadster = DesignScale(
        .roadster, compact: false,
        gaps: Gaps(group: 16, section: 24, page: 40),
        gutter: 24, sideList: 248, content: 960)
    public static let roadsterCompact = DesignScale(
        .roadster, compact: true,
        gaps: Gaps(group: 16, section: 20, page: 24),
        gutter: 16, sideList: 224, content: 960)

    fileprivate init(_ layout: WorkspaceLayout, compact: Bool, gaps: Gaps, gutter: CGFloat,
                 sideList: CGFloat, content: CGFloat) {
        self.layout = layout
        self.compact = compact
        self.gaps = gaps
        grid = Grid(gutter: gutter, sideList: sideList, content: content, card: 264,
                    confirm: 440, form: 560, sheet: 680, editor: 880)
        // Severance's pixel glyphs are drawn on a 32 px grid, so they are only sharp at 16 and 32 pt.
        glyphs = layout == .severance ? Glyphs(inline: 16, control: 16, header: 16, feature: 32)
            : Glyphs(inline: 12, control: 16, header: 20, feature: 32)
        // The monospaced layouts set a wider letter, so their large steps are one size down.
        let mono = layout == .silo || layout == .severance
        type = [.label: 11, .text: 13, .title: mono ? 14 : 15, .heading: mono ? 17 : 18,
                .display: mono ? 21 : 22, .hero: mono ? 28 : 30]
        leading = [.label: 2, .text: 4, .title: 2, .heading: 2, .display: 0, .hero: 0]
    }
}

/// The small spacing steps, the same in every layout.
public enum Gap {
    /// Between the parts of one mark: a meter's cells, a key's two lines.
    public static let hair: CGFloat = 2
    /// Between the lines of one item, and from a small icon to its label.
    public static let tight: CGFloat = 4
    /// From an icon to its label, and between neighbouring controls.
    public static let close: CGFloat = 8
    /// Inside a control or a row, left and right. Between fields in a form.
    public static let inside: CGFloat = 12

    public static let steps: [CGFloat] = [hair, tight, close, inside]
}

/// Heights, the same in every layout. Controls side by side always share one.
public enum Height {
    /// A status mark or a checkbox.
    public static let mark: CGFloat = 16
    /// A tag.
    public static let tag: CGFloat = 20
    /// A control inside a bar or a row.
    public static let small: CGFloat = 24
    /// A button, field or picker on a page.
    public static let control: CGFloat = 28
    /// A dialog's answers and the title bar's keys.
    public static let large: CGFloat = 32
    /// A list row with one line.
    public static let row: CGFloat = 36
    /// A panel's header and a page's footer.
    public static let bar: CGFloat = 40
    /// A page's header, and a list row with two lines.
    public static let header: CGFloat = 48

    public static let steps: [CGFloat] = [mark, tag, small, control, large, row, bar, header]
}

/// How thick a line is, in points. Every stroke on a surface is one of these.
public enum LineWeight {
    /// One device pixel at 2x: a texture's own lines.
    public static let fine: CGFloat = 0.5
    /// Rules, outlines and dividers.
    public static let rule: CGFloat = 1
    /// A selected or lit outline.
    public static let frame: CGFloat = 1.5
    /// The keyboard focus ring and an edge mark.
    public static let strong: CGFloat = 2
    /// The one heavy stroke on a drawing.
    public static let heavy: CGFloat = 3

    public static let steps: [CGFloat] = [fine, rule, frame, strong, heavy]
}

/// Light, glass and shadow. Never text: quieter text has its own solid colour.
public enum Light {
    public static let trace = 0.04
    public static let faint = 0.08
    public static let soft = 0.14
    public static let low = 0.24
    public static let mid = 0.4
    public static let half = 0.55
    public static let strong = 0.7
    public static let full = 0.86

    public static let steps = [trace, faint, soft, low, mid, half, strong, full]
}

/// Letter spacing.
public enum Tracking {
    /// Headings of 18 pt and up, drawn together.
    public static let heading: CGFloat = -0.3
    /// Short labels in capitals.
    public static let caps: CGFloat = 0.5
    /// A wordmark or a dialog's capital title.
    public static let wide: CGFloat = 1.2

    public static let steps: [CGFloat] = [heading, caps, wide]
}

/// How long a change takes, in seconds. Arriving and leaving use different curves; see `WorkspaceMotion`.
public enum MotionStep {
    /// A press.
    public static let press = 0.08
    /// Hover, focus and selection.
    public static let state = 0.14
    /// A menu or a popover.
    public static let menu = 0.18
    /// A dialog, a drawer or a panel.
    public static let panel = 0.26
    /// The one set piece on a surface: the bin, the folder.
    public static let piece = 0.45

    public static let steps = [press, state, menu, panel, piece]
}
