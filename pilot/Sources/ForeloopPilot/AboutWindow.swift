import AppKit
import ForeloopCore
import SwiftUI

/// Foreloop's About window (D-059), as logo round two's presentation draws it (taste-board/themes/studies/logo-r2,
/// "About Foreloop"): the app icon, the lockup (the face beside lowercase "foreloop" in Satoshi Bold, outlined by
/// scripts/make-wordmark.swift), the version and one line on what Foreloop is. The lockup is a template image, so it
/// takes the window's text colour in light and dark.
struct AboutForeloopView: View {
    static let windowID = "about"
    /// The presentation sets the lockup at 34 points; the outline's box is 5394 by 973 units at 1000 per em.
    private static let lockupSize: CGFloat = 34
    private static let lockupAspect: CGFloat = 5394 / 973

    static let lockup: NSImage? = {
        guard let url = Bundle.module.url(forResource: "foreloop-lockup", withExtension: "svg", subdirectory: "Marks"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return image
    }()

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info["CFBundleVersion"] as? String
        return InterfaceLanguage.format("Version %@", short) + (build.map { " (\($0))" } ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                // The presentation's 172-point image holds a smaller machine than the icon file's grid; at 136 the
                // machine matches it, its screen 86 points below the window's top and the lockup 24 below the icon.
                .frame(width: 136, height: 136)
                .accessibilityHidden(true)
                .padding(.bottom, 24)
            if let lockup = Self.lockup {
                Image(nsImage: lockup)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: Self.lockupSize * 0.973 * Self.lockupAspect, height: Self.lockupSize * 0.973)
                    .foregroundStyle(.primary)
                    .accessibilityLabel("Foreloop")
            } else {
                Text("foreloop").font(.system(size: Self.lockupSize, weight: .bold))
            }
            Text(version)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(height: 17.5)
                .padding(.top, Gap.inside)
                .padding(.bottom, Gap.tight)
            Text(verbatim: InterfaceLanguage.text("A Mac terminal for you and your agents."))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(height: 20)
        }
        .padding(.horizontal, 28)
        .padding(.top, 71)
        .padding(.bottom, 38)
        .frame(width: 340)
        .ignoresSafeArea()
    }
}

/// The app menu's "About Foreloop", opening the window above in place of the standard panel.
struct AboutForeloopCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(InterfaceLanguage.format("About %@", BuildVariant.appName)) { openWindow(id: AboutForeloopView.windowID) }
    }
}

/// `--probe-about`: draws the About window in light and dark, on the window background, for the side-by-side check
/// against the round-two presentation, and fails if the lockup is missing from the app's resources.
@MainActor
struct AboutProbe {
    let directory: URL

    func run() throws {
        guard AboutForeloopView.lockup != nil else {
            throw NSError(domain: "AboutProbe", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "The lockup is not in the app's resources"])
        }
        for (name, scheme) in [("light", ColorScheme.light), ("dark", ColorScheme.dark)] {
            let view = AboutForeloopView()
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.cgImage else {
                throw NSError(domain: "AboutProbe", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "The About window did not draw (\(name))"])
            }
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            try data?.write(to: directory.appendingPathComponent("about-\(name).png"))
        }
        try "About probe: the lockup loaded; drew about-light.png and about-dark.png.\n"
            .write(to: directory.appendingPathComponent("about-report.txt"), atomically: true, encoding: .utf8)
    }
}
