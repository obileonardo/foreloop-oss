import AppKit
import ForeloopCore
import SwiftUI
import WebKit

@MainActor
final class ProjectPreview: NSObject, ObservableObject, WKNavigationDelegate {
    struct Checkpoint: Identifiable {
        let id = UUID()
        let time = Date()
        let image: NSImage
        let path: String
    }

    let project: RegisteredProject
    @Published var address = ""
    @Published private(set) var page: WKWebView?
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    @Published private(set) var checkpoints: [Checkpoint] = []
    @Published private(set) var capturing = false
    @Published var selected: UUID?
    private var origin: ProjectPreviewAddress?
    private var preparation: Task<Void, Never>?

    init(project: RegisteredProject) {
        self.project = project
    }

    func open() {
        guard let destination = ProjectPreviewAddress(address) else {
            message = "Enter localhost or a loopback address with a port."
            return
        }
        selected = nil
        message = nil
        preparation?.cancel()
        loading = true
        if origin?.allows(destination.url) == true, let page {
            page.load(URLRequest(url: destination.url))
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
                let view = WKWebView(frame: .zero, configuration: configuration)
                view.navigationDelegate = self
                view.allowsBackForwardNavigationGestures = true
                origin = destination
                page = view
                view.load(URLRequest(url: destination.url))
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
        preparation?.cancel()
        preparation = nil
        page?.navigationDelegate = nil
        page?.stopLoading()
        page = nil
        origin = nil
        loading = false
    }

    func snapshot() {
        guard let page, !loading, !capturing, let url = page.url, origin?.allows(url) == true else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: min(1_280, page.bounds.width))
        capturing = true
        page.takeSnapshot(with: configuration) { [weak self, weak page] image, _ in
            guard let self else { return }
            capturing = false
            guard let page, page === self.page, page.url == url else { return }
            guard let image else { message = "Couldn’t capture this page. Try again."; return }
            let item = Checkpoint(image: image, path: url.path.isEmpty ? "/" : url.path)
            checkpoints = [item] + checkpoints.prefix(4)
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
            ZStack {
                if let shot = preview.checkpoints.first(where: { $0.id == preview.selected }) {
                    Image(nsImage: shot.image).resizable().scaledToFit()
                        .accessibilityLabel(InterfaceLanguage.format("Preview snapshot of %@", shot.path))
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
            if preview.page != nil {
                WorkspaceRule(.frame)
                HStack(spacing: Gap.inside) {
                    if !preview.checkpoints.isEmpty {
                        WorkspaceMenuButton("Snapshots", help: InterfaceLanguage.text("The last five captures are held in memory while this preview is open."), size: .small) {
                            [PickerMenuItem(title: InterfaceLanguage.text("Live page"), selected: preview.selected == nil) { preview.selected = nil }]
                                + preview.checkpoints.map { shot in
                                    PickerMenuItem(title: "\(shot.time.formatted(date: .omitted, time: .standard))   \(shot.path)", selected: preview.selected == shot.id) {
                                        preview.selected = shot.id
                                    }
                                }
                        } label: {
                            Text(verbatim: InterfaceLanguage.text(preview.selected == nil ? "Live page" : "Snapshots"))
                        }
                    }
                    Spacer(minLength: 0)
                    if preview.selected != nil {
                        WorkspaceButton("Return to Live", size: .small) { preview.selected = nil }
                    } else {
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
