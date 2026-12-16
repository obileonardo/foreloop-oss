import AppKit
import ForeloopCore
import SwiftUI

/// A shared pane as the person watching sees it: its whole width, from the newest line up.
struct SharedScreenView: View {
    let frame: String
    let style: WorkspaceStyle
    /// The widest line seen while this pane is shared, so the letters do not change size from one frame to the next.
    @State private var widest: CGFloat = 0

    private static let size: CGFloat = 12
    private static let padding: CGFloat = 12
    private static let smallest: CGFloat = 172

    var body: some View {
        let text = CallMessage.visibleRows(frame)
        GeometryReader { area in
            let size = CallMessage.fontSize(Self.size, lineWidth: widest, available: area.size.width - 2 * Self.padding)
            ScrollView(.vertical) {
                Text(verbatim: text).font(style.monoFont(size: size)).fixedSize().textSelection(.disabled)
                    .padding(Self.padding)
                    .frame(maxWidth: .infinity, minHeight: area.size.height, alignment: .topLeading)
            }
            .defaultScrollAnchor(.bottom)
        }
        .frame(maxWidth: .infinity, minHeight: Self.smallest, maxHeight: .infinity)
        .background(style.terminal)
        .onChange(of: text, initial: true) { _, text in widest = max(widest, Self.width(of: text)) }
    }

    private static func width(of text: String) -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        return text.split(separator: "\n").map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
    }
}
