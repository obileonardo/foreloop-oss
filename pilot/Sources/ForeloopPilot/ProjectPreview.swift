import AppKit
import ForeloopCore
import SwiftUI
import WebKit

/// SwiftUI can attach a web view before sizing it, or size it before attachment.
/// Give WebKit a real initial viewport in either order. Keep only the latest request.
@MainActor
final class PreviewWebView: WKWebView {
    private var pending: URLRequest?

    func openWhenReady(_ url: URL) {
        pending = URLRequest(url: url)
        startIfReady()
    }

    func cancelPendingLoad() { pending = nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        startIfReady()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        startIfReady()
    }

    private func startIfReady() {
        guard let request = pending, window != nil, !bounds.isEmpty else { return }
        pending = nil
        load(request)
    }
}

@MainActor
final class ProjectPreview: NSObject, ObservableObject, WKNavigationDelegate {
    struct Checkpoint: Identifiable {
        let id = UUID()
        let time: Date
        let image: NSImage?
        let path: String
        let entry: PreviewHistory.Entry?

        init(image: NSImage, path: String) {
            self.image = image
            self.path = path
            time = Date()
            entry = nil
        }

        init(entry: PreviewHistory.Entry) {
            self.entry = entry
            time = entry.time
            image = entry.image.map { NSImage(cgImage: $0, size: .zero) }
            path = InterfaceLanguage.text(image == nil ? "Unreadable snapshot" : "Saved on Mac")
        }
    }

    let project: RegisteredProject
    @Published var address = ""
    @Published private(set) var page: PreviewWebView?
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    @Published private(set) var temporary: [Checkpoint] = []
    @Published private(set) var saved: [Checkpoint] = []
    @Published private(set) var updating = false
    @Published private(set) var historyError: String?
    private let history: PreviewHistory?
    var canSave: Bool { history != nil && !updating }
    var checkpoints: [Checkpoint] { temporary + saved }
    var selection: Checkpoint? { checkpoints.first { $0.id == selected } }
    @Published private var captureID: UUID?
    var capturing: Bool { captureID != nil }
    @Published var selected: UUID?
    private var origin: ProjectPreviewAddress?
    private var preparation: Task<Void, Never>?

    init(project: RegisteredProject, history: PreviewHistory?) {
        self.project = project
        self.history = history
        super.init()
        updateHistory()
    }

    func review(_ shot: Checkpoint, in model: PilotModel) {
        guard canSave, selected == shot.id else { return }
        let removing = shot.entry != nil
        _ = model.ask(WorkspaceConfirmation(
            title: removing ? "Remove saved snapshot?" : "Save snapshot on this Mac?",
            message: InterfaceLanguage.text(removing
                ? "This permanently removes this image from the project’s saved snapshots."
                : "Anything visible in this image, including private data, will stay on this Mac until you remove it."),
            confirmTitle: removing ? "Remove" : "Save on Mac",
            confirm: { [weak self] in
                guard let self, model.projectPreview === self, selected == shot.id else { return }
                updateHistory(changing: shot)
            }))
    }

    private func updateHistory(changing shot: Checkpoint? = nil) {
        guard let history, !updating else { return }
        updating = true
        historyError = nil
        Task {
            defer { updating = false }
            do {
                var newSlot: String?
                if let entry = shot?.entry {
                    try await history.remove(entry)
                } else if let shot {
                    guard let image = shot.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    else { throw PreviewHistory.Failure.invalid }
                    newSlot = try await history.save(image, project: project.path)
                    temporary.removeAll { $0.id == shot.id }
                }
                saved = try await history.load(project: project.path).map(Checkpoint.init(entry:))
                if let shot, selected == shot.id {
                    selected = saved.first { $0.entry?.slot == newSlot }?.id
                }
            } catch PreviewHistory.Failure.full {
                historyError = "Remove a saved snapshot before saving another. Each project can keep five."
            } catch PreviewHistory.Failure.invalid {
                historyError = "This snapshot is too large. Try a smaller preview."
            } catch {
                historyError = "Couldn’t access saved snapshots. Reopen the preview to retry."
            }
        }
    }

    func open() {
        guard let destination = ProjectPreviewAddress(address) else {
            message = "Enter localhost or a loopback address with a port."
            return
        }
        captureID = nil
        selected = nil
        message = nil
        preparation?.cancel()
        loading = true
        if origin?.allows(destination.url) == true, let page {
            page.openWhenReady(destination.url)
            return
        }
        stop()
        loading = true
        preparation = Task { [weak self] in
            do {
                let rules = try await Self.localRules(for: destination.url)
                guard !Task.isCancelled, let self else { return }
                let configuration = WKWebViewConfiguration()
                configuration.websiteDataStore = .nonPersistent()
                configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
                configuration.userContentController.add(rules)
                let view = PreviewWebView(frame: .zero, configuration: configuration)
                view.navigationDelegate = self
                view.allowsBackForwardNavigationGestures = true
                origin = destination
                page = view
                view.openWhenReady(destination.url)
            } catch {
                guard !Task.isCancelled else { return }
                self?.loading = false
                self?.message = "Couldn’t prepare a local preview. Try again."
            }
        }
    }

    private static func localRules(for url: URL) async throws -> WKContentRuleList {
        guard let host = url.host, let port = url.port else { throw URLError(.badURL) }
        let literal = NSRegularExpression.escapedPattern(for: host)
        let schemes = url.scheme?.lowercased() == "https" ? ["https", "wss"] : ["http", "ws"]
        var filters = schemes.map { "^\($0)://\(literal):\(port)/" }
        if port == (schemes.first == "https" ? 443 : 80) {
            filters += schemes.map { "^\($0)://\(literal)/" }
        }
        filters += ["^data:", "^blob:"]
        var rules = [["trigger": ["url-filter": ".*"], "action": ["type": "block"]]]
        for filter in filters {
            rules.append(["trigger": ["url-filter": filter], "action": ["type": "ignore-previous-rules"]])
        }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: rules), as: UTF8.self)
        return try await withCheckedThrowingContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "ForeloopLocalPreview",
                                                                     encodedContentRuleList: json) { list, error in
                if let list { continuation.resume(returning: list) }
                else { continuation.resume(throwing: error ?? URLError(.cannotLoadFromNetwork)) }
            }
        }
    }

    func stop() {
        captureID = nil
        preparation?.cancel()
        preparation = nil
        page?.cancelPendingLoad()
        page?.navigationDelegate = nil
        page?.stopLoading()
        page = nil
        origin = nil
        loading = false
    }

    func snapshot() {
        guard let page, !loading, !page.isLoading, !capturing, message == nil, selected == nil,
              page.window != nil, !page.visibleRect.isEmpty, let url = page.url, origin?.allows(url) == true else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.snapshotWidth = NSNumber(value: min(1_280, page.bounds.width))
        let request = UUID()
        captureID = request
        page.takeSnapshot(with: configuration) { [weak self, weak page] image, _ in
            guard let self, captureID == request else { return }
            captureID = nil
            guard let page, page === self.page, page.url == url, !page.isLoading,
                  !loading, selected == nil, message == nil else { return }
            guard let image else { message = "Couldn’t capture this page. Try again."; return }
            let item = Checkpoint(image: image, path: url.path.isEmpty ? "/" : url.path)
            temporary = [item] + temporary.prefix(4)
            selected = item.id
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url, origin?.allows(url) == true,
              navigationAction.targetFrame != nil, !navigationAction.shouldPerformDownload else {
            if navigationAction.targetFrame?.isMainFrame != false {
                message = "Preview stays on the selected local server."
                loading = false
            }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard let url = navigationResponse.response.url, origin?.allows(url) == true,
              navigationResponse.canShowMIMEType else {
            if navigationResponse.isForMainFrame {
                loading = false
                message = "This page can’t be displayed in the local preview."
            }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        captureID = nil
        loading = true
        message = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        if let url = webView.url { address = url.absoluteString }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        captureID = nil
        failed(URLError(.networkConnectionLost))
    }

    private func failed(_ error: Error) {
        guard (error as? URLError)?.code != .cancelled else { return }
        loading = false
        message = "Check the local server and port, then choose Open to retry."
    }
}

private struct LocalPage: NSViewRepresentable {
    let page: WKWebView
    func makeNSView(context: Context) -> WKWebView { page }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct ProjectPreviewPane: View {
    @ObservedObject var preview: ProjectPreview
    let style: WorkspaceStyle
    let model: PilotModel
    let close: () -> Void
    @FocusState private var editing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Gap.close) {
                if let page = preview.page {
                    WorkspaceButton("Back", role: .quiet) { preview.selected = nil; page.goBack() }
                        .disabled(!page.canGoBack)
                }
                WorkspaceField("localhost:3000", text: $preview.address, name: "Local server address")
                    .focused($editing)
                    .onSubmit { preview.open() }
                WorkspaceButton("Open", spoken: "Open local preview", action: preview.open)
                    .disabled(preview.address.isEmpty)
                if let page = preview.page {
                    WorkspaceIconButton(icon: .refresh, label: "Reload preview") {
                        preview.selected = nil
                        page.reload()
                    }
                }
                WorkspaceIconButton(icon: .close, label: "Close project preview", action: close)
            }
            .padding(.horizontal, Gap.inside).frame(height: Height.header)
            WorkspaceRule(.frame)
            if let message = preview.message {
                SheetNote(message, alert: true).padding(Gap.inside)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let error = preview.historyError {
                SheetNote(error, alert: true).padding(Gap.inside)
            }
            ZStack {
                if let shot = preview.selection {
                    if let image = shot.image {
                        Image(nsImage: image).resizable().scaledToFit()
                            .accessibilityLabel(InterfaceLanguage.format("Preview snapshot of %@", shot.path))
                    } else {
                        SheetNote("Unreadable snapshot", alert: true).padding(Gap.inside)
                    }
                } else if let page = preview.page {
                    LocalPage(page: page).id(ObjectIdentifier(page))
                } else if !preview.loading {
                    WorkspaceEmpty(icon: .externalLink, title: preview.project.name, message: "Open this project’s running local server.") { EmptyView() }
                        .padding(style.gaps.group)
                }
                if preview.loading && preview.selected == nil {
                    WorkspaceProgress(label: "Loading preview")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(style.terminal)
            if let shot = preview.selection {
                WorkspaceRule(.frame)
                HStack(spacing: Gap.close) {
                    Text(verbatim: shot.time.formatted(date: .numeric, time: .shortened))
                        .lineLimit(1).foregroundStyle(style.secondary)
                    Spacer(minLength: 0)
                    WorkspaceButton(shot.entry == nil ? "Save on Mac" : "Remove", size: .small,
                                    spoken: shot.entry == nil ? nil : "Remove saved snapshot") {
                        preview.review(shot, in: model)
                    }
                    .disabled(!preview.canSave)
                }
                .padding(.horizontal, Gap.inside).frame(height: Height.bar)
            }
            if preview.page != nil || !preview.checkpoints.isEmpty {
                WorkspaceRule(.frame)
                HStack(spacing: Gap.inside) {
                    if !preview.checkpoints.isEmpty {
                        WorkspaceMenuButton("Snapshots", help: InterfaceLanguage.text("Captures are temporary unless you save them on this Mac."), size: .small) {
                            (preview.page == nil ? [] : [PickerMenuItem(title: InterfaceLanguage.text("Live page"), selected: preview.selected == nil) { preview.selected = nil }])
                                + preview.checkpoints.map { shot in
                                    PickerMenuItem(title: "\(shot.time.formatted(date: shot.entry == nil ? .omitted : .numeric, time: .standard))   \(shot.path)", selected: preview.selected == shot.id) {
                                        preview.selected = shot.id
                                    }
                                }
                        } label: {
                            Text(verbatim: InterfaceLanguage.text(preview.page != nil && preview.selected == nil ? "Live page" : "Snapshots"))
                        }
                    }
                    Spacer(minLength: 0)
                    if preview.page != nil && preview.selected != nil {
                        WorkspaceButton("Return to Live", size: .small) { preview.selected = nil }
                    } else if preview.page == nil, let latest = preview.saved.first, preview.selected == nil {
                        WorkspaceButton("Open latest", size: .small) { preview.selected = latest.id }
                    } else if preview.page != nil {
                        WorkspaceButton("Capture", size: .small, action: preview.snapshot)
                            .disabled(preview.loading || preview.capturing || preview.message != nil)
                            .workspaceHelp("Keep a temporary snapshot in this project preview.")
                    }
                }
                .padding(.horizontal, Gap.inside).frame(height: Height.bar)
            }
        }
        .font(style.uiFont(.text)).foregroundStyle(style.ink)
        .background(style.sidebar)
        .onAppear { if preview.page == nil { editing = true } }
    }
}
