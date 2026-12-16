import ForeloopCore
import SwiftUI

// Everything that opens over the terminal and holds more than a question is made of this: a bar that names it, a list
// down one side when there is something to choose from, the thing itself, and a foot with the answer at the right.

/// Three heights. The widths are the grid's: `confirm`, `form`, `sheet` and `editor`.
enum SheetHeight {
    static let short: CGFloat = 320
    static let medium: CGFloat = 420
    static let tall: CGFloat = 508
}

struct SheetFrame<Tools: View, Side: View, Content: View, Foot: View>: View {
    private let title: String
    private let icon: WorkspaceIcon?
    private let detail: String?
    private let width: KeyPath<DesignScale.Grid, CGFloat>
    private let height: CGFloat
    /// A foot with nothing to say yet is left out.
    private let footed: Bool
    private let close: () -> Void
    private let tools: Tools
    private let side: Side
    private let content: Content
    private let foot: Foot
    @Environment(\.workspaceStyle) private var style
    /// The tube's program window says how much room there is inside it.
    @Environment(\.severanceProgramSize) private var programSize

    init(_ title: String, icon: WorkspaceIcon? = nil, detail: String? = nil, width: KeyPath<DesignScale.Grid, CGFloat> = \.editor, height: CGFloat = SheetHeight.tall, footed: Bool = true,
         onClose close: @escaping () -> Void, @ViewBuilder tools: () -> Tools = { EmptyView() }, @ViewBuilder side: () -> Side = { EmptyView() },
         @ViewBuilder content: () -> Content, @ViewBuilder foot: () -> Foot = { EmptyView() }) {
        self.title = title
        self.icon = icon
        self.detail = detail
        self.width = width
        self.height = height
        self.footed = footed
        self.close = close
        self.tools = tools()
        self.side = side()
        self.content = content()
        self.foot = foot()
    }

    var body: some View {
        VStack(spacing: 0) {
            DialogHeader(title, icon: icon, detail: detail, onClose: close) { tools }
            HStack(spacing: 0) {
                if Side.self != EmptyView.self {
                    side.frame(width: style.grid.sideList).frame(maxHeight: .infinity, alignment: .top)
                    WorkspaceRule(.frame, vertical: true)
                }
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if Foot.self != EmptyView.self, footed {
                WorkspaceRule(.frame)
                HStack(spacing: Gap.close) { foot }
                    .padding(.horizontal, style.gaps.group)
                    .frame(height: Height.header)
            }
        }
        .foregroundStyle(style.ink)
        .background(style.sheetGround)
        .frame(width: min(style.grid[keyPath: width], programSize?.width ?? .infinity), height: min(height, programSize?.height ?? height))
        .onExitCommand(perform: close)
    }
}

extension WorkspaceStyle {
    /// What a window's contents lie on.
    var sheetGround: Color {
        switch chrome {
        case .severanceHousing: SeveranceDossierPalette.body
        case .siloRegister: SiloColors(siloTheme).ground
        case .pilotHUD: Color(hex: pilot.panel)
        case .controlPanel: Color(hex: panelTones.panel)
        }
    }
}

/// The list down a sheet's side: what it looks for above, its rows below, edge to edge.
struct SheetList<Rows: View>: View {
    private let search: String?
    @Binding private var query: String
    private let choose: () -> Void
    /// The row to keep in view, when the arrow keys can choose one out of sight.
    private let shown: AnyHashable?
    private let rows: Rows
    @Environment(\.workspaceStyle) private var style

    init(_ search: String? = nil, query: Binding<String> = .constant(""), shows shown: AnyHashable? = nil, onSubmit choose: @escaping () -> Void = {}, @ViewBuilder rows: () -> Rows) {
        self.search = search
        _query = query
        self.choose = choose
        self.shown = shown
        self.rows = rows()
    }

    var body: some View {
        VStack(spacing: 0) {
            if let search {
                WorkspaceSearchField(search, text: $query).onSubmit(choose).padding(Gap.inside)
                WorkspaceRule()
            }
            ScrollViewReader { proxy in
                WorkspaceScroll { LazyVStack(spacing: 0) { rows } }
                    .onChange(of: shown) { _, id in if let id { proxy.scrollTo(id) } }
            }
        }
    }
}

extension View {
    /// The arrow keys walk the list while its search field keeps the cursor.
    func choosesRows<ID: Hashable>(_ ids: [ID], selection: Binding<ID?>) -> some View {
        onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard !ids.isEmpty else { return .ignored }
            let now = selection.wrappedValue.flatMap { ids.firstIndex(of: $0) } ?? -1
            selection.wrappedValue = ids[min(max(now + (press.key == .upArrow ? -1 : 1), 0), ids.count - 1)]
            return .handled
        }
    }
}

/// One thing in that list: its name, and the line that tells it from its neighbours.
struct SheetRow: View {
    let title: String
    var detail: String? = nil
    var icon: WorkspaceIcon? = nil
    let selected: Bool
    let action: () -> Void
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        Button { InterfaceSounds.shared.press(.tab) { action() } } label: {
            HStack(spacing: Gap.close) {
                if let icon { CapsaGlyph(icon: icon, size: style.glyphs.control).foregroundStyle(selected ? style.ink : style.secondary) }
                VStack(alignment: .leading, spacing: Gap.hair) {
                    Text(verbatim: title).font(style.uiFont(.text, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    if let detail, !detail.isEmpty {
                        Text(verbatim: detail).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                    }
                }
            }
        }
        .buttonStyle(WorkspaceRowStyle(selected: selected, tall: detail != nil))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(title)
    }
}

/// Text that is read, not edited: a file, a transcript, what a command printed.
struct SheetText: View {
    let text: String
    /// Inside a page of other things it takes the height it needs and an edge of its own.
    var inset = false
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        if inset {
            words.padding(Gap.inside).background { FieldFace(state: ControlState()) }
        } else {
            ScrollView { words.padding(style.gaps.group) }.background(style.terminal)
        }
    }

    private var words: some View {
        Text(verbatim: text).font(style.monoFont(.label)).lineSpacing(style.scale.lineSpacing(.label))
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A sentence in the voice every sheet uses for one.
struct SheetNote: View {
    private let text: String
    private let alert: Bool
    @Environment(\.workspaceStyle) private var style

    init(_ text: String, alert: Bool = false) {
        self.text = InterfaceLanguage.text(text)
        self.alert = alert
    }

    var body: some View {
        Text(verbatim: text).font(style.uiFont(.label)).lineSpacing(style.scale.lineSpacing(.label)).monospacedDigit()
            .foregroundStyle(alert ? style.alert : style.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(alert ? .updatesFrequently : [])
    }
}

/// The left end of a foot: how things stand, or what went wrong. Two lines at most, so the answer keeps its place.
struct SheetStatus: View {
    private let text: String?
    private let alert: Bool
    @Environment(\.workspaceStyle) private var style

    init(_ text: String?, alert: Bool = false) {
        self.text = text.map(InterfaceLanguage.text)
        self.alert = alert
    }

    var body: some View {
        Text(verbatim: text ?? "").font(style.uiFont(.label)).monospacedDigit()
            .foregroundStyle(alert ? style.alert : style.secondary)
            .lineLimit(2)
            .help(text ?? "")
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A heading and what belongs under it, one step apart.
struct SheetSection<Content: View>: View {
    private let title: String
    private let content: Content
    @Environment(\.workspaceStyle) private var style

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            SectionTitle(title)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// The scrolling page inside a sheet, with one margin and one gap between its sections.
struct SheetPage<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        WorkspaceScroll {
            VStack(alignment: .leading, spacing: style.gaps.group) { content }
                .padding(style.gaps.group)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
