import ForeloopCore
import SwiftUI

struct ProjectContextCostView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let paths: [String]
    let style: WorkspaceStyle
    @State private var cost: ProjectContextCost?
    @State private var failed = false
    @State private var target: String
    @State private var comparisonWindows: [String: String] = [:]

    init(model: PilotModel, project: RegisteredProject, paths: [String], style: WorkspaceStyle) {
        self.model = model
        self.project = project
        self.paths = paths
        self.style = style
        _target = State(initialValue: model.activeSpaceID == "shell" ? "codex" : model.activeSpaceID)
    }

    private var platforms: [SpaceDefinition] {
        let defaults = SpaceDefinition.defaultEight.filter { $0.id != "shell" }
        let known = Set(defaults.map(\.id))
        return defaults + model.spaces.map(\.definition).filter { $0.id != "shell" && !known.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let cost {
                    Text("≈ \(cost.estimatedTokens.formatted()) tokens")
                        .font(style.uiFont(size: 19, weight: .semibold).monospacedDigit())
                        .accessibilityIdentifier("context.cost.estimate")
                    Text("\(cost.fileCount) files · \(cost.byteCount.formatted()) bytes")
                        .foregroundStyle(style.secondary)
                    WorkspaceMenuPicker(label: "Compare with", selection: $target,
                                        options: platforms.map { .init(value: $0.id, title: $0.name) },
                                        style: style, fillWidth: true)
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in
                        windowComparison(cost, at: timeline.date)
                    }
                    Text("Estimated at four UTF-8 bytes per token. Actual counts vary by model and language.")
                        .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
                    if !cost.omitted.isEmpty {
                        Text("Omitted files").fontWeight(.semibold)
                        ForEach(Array(cost.omitted.enumerated()), id: \.offset) { item in
                            Text(verbatim: item.element).textSelection(.enabled)
                        }
                    }
                } else if failed {
                    Text("The project folder could not be read.").foregroundStyle(style.alert)
                } else {
                    ProgressView().controlSize(.small).accessibilityLabel("Measuring context files")
                }
            }
            .font(style.uiFont(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 4)
        }
        .task(id: paths) {
            cost = nil
            failed = false
            do {
                try await Task.sleep(for: .milliseconds(150))
                let result = try await Task.detached { [project, paths] in
                    try ProjectContextCost(project: project, paths: paths)
                }.value
                try Task.checkCancellation()
                cost = result
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    @ViewBuilder private func windowComparison(_ cost: ProjectContextCost, at date: Date) -> some View {
        let reading = model.contextReading(for: target)
        let reported = reading?.isStale(at: date) == false ? reading?.windowTokens : nil
        let input = comparisonWindows[target] ?? ""
        let manual = Int(input).flatMap { $0 > 0 ? $0 : nil }
        VStack(alignment: .leading, spacing: 6) {
            if let reported, reported > 0 {
                Text("Reported window · \(reported.formatted()) tokens")
            } else {
                Text("Window size unavailable from this session.").foregroundStyle(style.secondary)
                TextField("Comparison window in tokens", text: Binding(
                    get: { comparisonWindows[target] ?? "" },
                    set: { comparisonWindows[target] = $0 }
                )).workspaceField(style).accessibilityLabel("Comparison window in tokens")
                if !input.isEmpty && manual == nil {
                    Text("Enter a positive whole number.").foregroundStyle(style.alert)
                }
            }
            if let share = cost.share(of: reported ?? manual) {
                let minimum = 0.0001
                let display = share > 0 && share < minimum
                    ? "<" + minimum.formatted(.percent.precision(.fractionLength(2)))
                    : share.formatted(.percent.precision(.fractionLength(0...2)))
                Text("Estimated share · \(display)")
                    .fontWeight(.semibold).monospacedDigit()
            }
        }
    }
}
