import ForeloopCore
import GhosttyTerminal
import SwiftUI

@MainActor
final class TerminalFind: ObservableObject {
    enum Direction: String { case next, previous }

    @Published var query = "" {
        didSet { if query != oldValue { scheduleSearch() } }
    }
    @Published private(set) var total: Int?
    @Published private(set) var selected: Int?
    @Published private(set) var focusRequest = 0
    @Published private(set) var unavailable = false

    private weak var terminal: TerminalViewState?
    private var searchTask: Task<Void, Never>?
    private var submittedQuery: String?

    init(terminal: TerminalViewState) {
        self.terminal = terminal
        terminal.onSearch = { [weak self] in self?.receive($0) }
    }

    func focus() { focusRequest += 1 }

    func navigate(_ direction: Direction) {
        guard let total, total > 0 else { return }
        terminal?.performBindingAction("navigate_search:\(direction.rawValue)")
    }

    func close(restoreFocus: Bool) {
        searchTask?.cancel()
        guard let terminal else { return }
        terminal.onSearch = nil
        terminal.performBindingAction("end_search")
        if restoreFocus { terminal.requestFocus() }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        total = nil
        selected = nil
        unavailable = false
        submittedQuery = nil
        if query.isEmpty {
            terminal?.performBindingAction("search:")
            return
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            submittedQuery = query
            unavailable = terminal?.performBindingAction("search:\(query)") != true
        }
    }

    private func receive(_ event: TerminalSearchEvent) {
        guard !query.isEmpty, submittedQuery == query else { return }
        switch event {
        case .total(let count): total = count
        case .selected(let index): selected = index
        case .started, .ended: break
        }
    }
}

struct TerminalFindBar: View {
    @ObservedObject var find: TerminalFind
    let style: WorkspaceStyle
    let close: () -> Void
    @FocusState private var fieldFocused: Bool

    var body: some View {
        HStack(spacing: Gap.close) {
            WorkspaceSearchField("Find in terminal", text: $find.query, size: .small)
                .focused($fieldFocused)
                .onSubmit { find.navigate(.next) }
                .frame(minWidth: 120, maxWidth: 280)
                .accessibilityIdentifier("terminal-find-field")
            Text(status)
                .font(style.uiFont(.label).monospacedDigit())
                .foregroundStyle(style.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            navigationButton(.previous, label: InterfaceLanguage.text("Previous match"))
            navigationButton(.next, label: InterfaceLanguage.text("Next match"))
            WorkspaceIconButton(icon: .close, label: "Close Find", size: .small, action: close)
        }
        .foregroundStyle(style.ink)
        .padding(.horizontal, Gap.inside)
        .frame(height: Height.bar)
        .background(style.consoleReadout)
        .overlay(alignment: .bottom) { WorkspaceRule(.frame) }
        .onChange(of: find.focusRequest, initial: true) { _, _ in fieldFocused = true }
        .onExitCommand(perform: close)
    }

    private var status: String {
        if find.query.isEmpty { return "" }
        if find.unavailable { return InterfaceLanguage.text("Search unavailable") }
        guard let total = find.total else { return InterfaceLanguage.text("Searching…") }
        if total == 0 { return InterfaceLanguage.text("No matches") }
        if let selected = find.selected, selected < total { return "\(selected + 1) / \(total)" }
        return InterfaceLanguage.format(total == 1 ? "%@ match" : "%@ matches", total.formatted())
    }

    private func navigationButton(_ direction: TerminalFind.Direction, label: String) -> some View {
        Button { InterfaceSounds.shared.press { find.navigate(direction) } } label: {
            CapsaGlyph(icon: .chevron, size: style.glyphs.inline)
                .rotationEffect(direction == .previous ? .degrees(180) : .zero)
        }
        .buttonStyle(WorkspaceButtonStyle(role: .quiet, size: .small, iconOnly: true))
        .disabled((find.total ?? 0) == 0)
        .workspaceHelp(label)
        .accessibilityLabel(InterfaceLanguage.text(label))
    }
}
