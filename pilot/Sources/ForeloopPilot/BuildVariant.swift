import Foundation

/// Daily builds are installed for real use. Every other bundle is a test build with its own name, bundle ID,
/// data folder and title bar marker, so it can't be mistaken for or share data with the daily app.
enum BuildVariant {
    static let isDaily = Bundle.main.object(forInfoDictionaryKey: "ForeloopBuildVariant") as? String == "daily"
    static var appName: String { isDaily ? "Foreloop" : "Foreloop Test" }
    /// Folder under Application Support that holds settings, Projects, Agents and Channels.
    static var dataFolder: String { isDaily ? "Foreloop" : "Foreloop Test" }

    // A visual probe must not inherit sidebar width, saved SSH destinations or mute state
    // from an interactive Test session. The app and its menu share the same suite.
    @MainActor private static let probeSuite: String? = {
        guard !isDaily, ProcessInfo.processInfo.arguments.contains("--probe-dir") else { return nil }
        return "com.elvisobi.foreloop.probe." + UUID().uuidString
    }()

    @MainActor static let preferences: UserDefaults = {
        guard let probeSuite else { return .standard }
        guard let defaults = UserDefaults(suiteName: probeSuite) else {
            preconditionFailure("Unable to isolate probe preferences")
        }
        return defaults
    }()

    @MainActor static func finishProbePreferences() {
        if let probeSuite { preferences.removePersistentDomain(forName: probeSuite) }
    }
}
