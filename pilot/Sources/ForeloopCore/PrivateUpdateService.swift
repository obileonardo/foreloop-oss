import Darwin
import Foundation

/// Private GitHub ZIPs can take several minutes on a slow connection.
/// Progress extends only the idle deadline, never the overall limit.
struct PrivateAssetProgress {
    private let end: TimeInterval
    private let limit: UInt64
    private var lastProgress: TimeInterval
    private var received: UInt64 = 0

    init(start: TimeInterval, limit: UInt64) {
        self.limit = limit
        lastProgress = start
        end = start + 30 * 60
    }

    mutating func accepts(_ bytes: UInt64, at now: TimeInterval) -> Bool {
        guard now < end, now - lastProgress < 180, bytes >= received, bytes <= limit else { return false }
        if bytes > received {
            received = bytes
            lastProgress = now
        }
        return true
    }
}

/// Run on a utility task. Never invoke a shell or inherit project credentials or search paths.
public struct PrivateUpdateService: Sendable {
    public let channel: PrivateUpdate.Channel
    public let repository: String
    public var isPublic: Bool { channel == .public }
    private var releases: String { "repos/\(repository)/releases" }
    private let app: URL
    private let running: String
    private let build: String
    private let gh: String?
    private var files: FileManager { .default }

    public init(bundle: Bundle = .main) {
        app = bundle.bundleURL
        running = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let rawRepo = bundle.object(forInfoDictionaryKey: "ForeloopUpdateRepository") as? String ?? Self.defaultRepository
        repository = PrivateUpdate.validRepository(rawRepo) ?? Self.defaultRepository
        let rawChannel = (bundle.object(forInfoDictionaryKey: "ForeloopUpdateChannel") as? String)?.lowercased()
        channel = rawChannel.flatMap(PrivateUpdate.Channel.init(rawValue:)) ?? Self.defaultChannel
        gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile)
    }

    public func check() throws -> PrivateUpdate? {
        try requireRunningCopy()
        let temporary = try workspace(in: files.temporaryDirectory)
        defer { try? files.removeItem(at: temporary) }
        let response = try fetch("/latest", in: temporary, limit: 2_000_000)
        return try PrivateUpdate.available(in: Data(contentsOf: response), running: running)
    }

    private func workspace(in parent: URL) throws -> URL {
        let folder = parent.appendingPathComponent(".Foreloop-update-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return folder
    }

    private func fetch(_ endpoint: String, in folder: URL, limit: Int, download: Bool = false) throws -> URL {
        if channel == .public {
            return try fetchPublicHTTPS(endpoint, in: folder, limit: limit, download: download)
        }
        return try api(endpoint, in: folder, limit: limit, download: download)
    }

    private func fetchPublicHTTPS(_ endpoint: String, in folder: URL, limit: Int, download: Bool) throws -> URL {
        guard let url = URL(string: "https://api.github.com/\(releases)\(endpoint)"),
              PrivateUpdate.allowedPublicDownloadURL(url) else { throw UpdateFailure.unavailable }
        let output = folder.appendingPathComponent(download ? "release.zip" : "release.json")
        guard files.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw UpdateFailure.install }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = download ? 30 : 15
        config.timeoutIntervalForResource = download ? 180 : 20
        let delegate = PublicUpdateSessionDelegate(allowAssetRedirect: download)
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue(download ? "application/octet-stream" : "application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Foreloop/\(running)", forHTTPHeaderField: "User-Agent")

        let semaphore = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable {
            var data: Data?
            var response: HTTPURLResponse?
            var error: Error?
        }
        let box = Box()
        let task = session.dataTask(with: request) { data, response, error in
            box.data = data
            box.response = response as? HTTPURLResponse
            box.error = error
            semaphore.signal()
        }
        task.resume()
        let timeoutSeconds: TimeInterval = download ? 185 : 25
        if semaphore.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            task.cancel()
            throw UpdateFailure.unavailable
        }
        guard box.error == nil, let response = box.response, response.statusCode == 200,
              let data = box.data, !data.isEmpty, data.count <= limit else {
            throw UpdateFailure.unavailable
        }
        try data.write(to: output, options: .atomic)
        return output
    }

    private func api(_ endpoint: String, in folder: URL, limit: Int, download: Bool = false) throws -> URL {
        guard let gh else { throw UpdateFailure.missingCLI }
        let output = folder.appendingPathComponent(download ? "release.zip" : "release.json")
        let headers = download ? ["-H", "Accept: application/octet-stream"] : []
        do {
            try run(gh, ["api", "--hostname", "github.com"] + headers + [releases + endpoint],
                    in: folder, output: output, maxSize: limit, timeout: 20, privateAsset: download)
        } catch {
            do {
                try run(gh, ["auth", "status", "--hostname", "github.com", "--active"],
                        in: folder, timeout: 10)
            } catch { throw UpdateFailure.signIn }
            throw UpdateFailure.unavailable
        }
        return output
    }

    private func run(_ tool: String, _ arguments: [String], in folder: URL, output: URL? = nil,
                     diagnostic: Bool = false, maxSize: Int = 1_000_000, timeout: TimeInterval = 30,
                     privateAsset: Bool = false) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = ["HOME": files.homeDirectoryForCurrentUser.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                               "LC_ALL": "C", "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1",
                               "GH_NO_EXTENSION_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"]
        let handle: FileHandle?
        if let output {
            guard files.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
            else { throw UpdateFailure.install }
            handle = try FileHandle(forWritingTo: output)
        } else { handle = nil }
        defer { try? handle?.close() }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = diagnostic ? FileHandle.nullDevice : (handle ?? FileHandle.nullDevice)
        process.standardError = diagnostic ? (handle ?? FileHandle.nullDevice) : FileHandle.nullDevice
        try process.run()
        let start = ProcessInfo.processInfo.systemUptime
        var progress = PrivateAssetProgress(start: start, limit: UInt64(maxSize))
        while process.isRunning {
            let now = ProcessInfo.processInfo.systemUptime
            let bytes = (try? handle?.offset()) ?? 0
            let allowed = privateAsset ? progress.accepts(bytes, at: now)
                : now < start + timeout && bytes <= UInt64(maxSize)
            if !allowed {
                process.terminate()
                throw UpdateFailure.unavailable
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        guard process.terminationStatus == 0, (try handle?.offset() ?? 0) <= UInt64(maxSize)
        else { throw UpdateFailure.unavailable }
    }

    private func info(_ bundle: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: bundle.appendingPathComponent("Contents/Info.plist"))
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == "com.elvisobi.foreloop.pilot",
              plist["CFBundleExecutable"] as? String == "ForeloopPilot",
              plist["ForeloopBuildVariant"] as? String == "daily",
              let number = plist["CFBundleVersion"] as? String, (Int(number) ?? 0) > 0
        else { throw UpdateFailure.wrongApp }
        return plist
    }

    private func requireRunningCopy() throws {
        let existing = try info(app)
        guard existing["CFBundleShortVersionString"] as? String == running,
              existing["CFBundleVersion"] as? String == build else { throw UpdateFailure.reopen }
    }

    private func verifiedTeam(_ bundle: URL, in folder: URL) throws -> String {
        let report = folder.appendingPathComponent("assessment")
        do {
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", bundle.path], in: folder)
            try run("/usr/bin/codesign", ["-d", "--verbose=4", bundle.path], in: folder, output: report, diagnostic: true)
            let lines = try String(contentsOf: report, encoding: .utf8).split(separator: "\n")
            guard let team = lines.first(where: { $0.hasPrefix("TeamIdentifier=") }),
                  team.dropFirst("TeamIdentifier=".count).count == 10,
                  lines.contains(where: { $0.hasPrefix("Authority=Developer ID Application:") }),
                  lines.contains(where: { $0.hasPrefix("CodeDirectory ") && $0.contains("runtime") })
            else { throw UpdateFailure.wrongApp }
            try run("/usr/sbin/spctl", ["--assess", "--type", "execute", "--verbose=4", bundle.path],
                    in: folder, output: report, diagnostic: true)
            guard try String(contentsOf: report, encoding: .utf8).split(separator: "\n").contains("source=Notarized Developer ID")
            else { throw UpdateFailure.wrongApp }
            return String(team)
        } catch { throw UpdateFailure.wrongApp }
    }

    public func install(_ update: PrivateUpdate) throws {
        let parent = app.deletingLastPathComponent().standardizedFileURL
        let supported = ["/Applications", files.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        guard supported.contains(parent.path), app.lastPathComponent == "Foreloop.app",
              parent.resolvingSymlinksInPath().path == parent.path, files.isWritableFile(atPath: parent.path)
        else { throw UpdateFailure.location }
        try installBesideApp(update)
    }

    private func inode(_ path: URL) throws -> UInt64 {
        let attributes = try files.attributesOfItem(atPath: path.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              let identity = attributes[.systemFileNumber] as? NSNumber else { throw UpdateFailure.wrongApp }
        return identity.uint64Value
    }

    // Also exercised against a disposable copy of a prior signed release in integration tests.
    func installBesideApp(_ update: PrivateUpdate) throws {
        try installBesideApp(update) { temporary in
            try fetch("/assets/\(update.assetID)", in: temporary, limit: update.size, download: true)
        }
    }

    func matchesDistribution(_ metadata: [String: Any]) -> Bool {
        guard let target = metadata["ForeloopUpdateRepository"] as? String,
              let feed = metadata["ForeloopUpdateChannel"] as? String else { return false }
        return feed == channel.rawValue && PrivateUpdate.validRepository(target) == target
            && target.lowercased() == repository.lowercased()
    }

    func installBesideApp(_ update: PrivateUpdate, download: (URL) throws -> URL) throws {
        let original = try inode(app)
        try requireRunningCopy()
        guard try PrivateUpdate.components(running).lexicographicallyPrecedes(PrivateUpdate.components(update.version))
        else { throw UpdateFailure.invalidRelease }
        let temporary = try workspace(in: files.temporaryDirectory)
        defer { try? files.removeItem(at: temporary) }
        let archive = try download(temporary)
        try update.verify(Data(contentsOf: archive, options: .mappedIfSafe))
        let listing = temporary.appendingPathComponent("listing")
        try run("/usr/bin/unzip", ["-Z", "-l", archive.path], in: temporary, output: listing, maxSize: 4_000_000)
        try PrivateUpdate.validateListing(String(contentsOf: listing, encoding: .utf8))

        let staging = try workspace(in: app.deletingLastPathComponent())
        var exchanged = false
        defer { if !exchanged { try? files.removeItem(at: staging) } }
        try run("/usr/bin/ditto", ["-x", "-k", archive.path, staging.path], in: temporary, timeout: 90)
        let next = staging.appendingPathComponent("Foreloop.app")
        let incoming = try inode(next)
        let metadata = try info(next)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard matchesDistribution(metadata),
              metadata["CFBundleShortVersionString"] as? String == update.version,
              let minimum = metadata["LSMinimumSystemVersion"] as? String,
              minimum.compare("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)", options: .numeric) != .orderedDescending,
              try verifiedTeam(next, in: temporary) == verifiedTeam(app, in: temporary)
        else { throw UpdateFailure.wrongApp }

        try requireRunningCopy()
        guard try inode(app) == original, try inode(next) == incoming else { throw UpdateFailure.reopen }
        guard renamex_np(app.path, next.path, UInt32(RENAME_SWAP)) == 0 else { throw UpdateFailure.install }
        // The original app remains in the private staging folder for rollback. Never terminate a PTY.
        exchanged = true
    }
}

private final class PublicUpdateSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let allowAssetRedirect: Bool
    private var redirects = 0

    init(allowAssetRedirect: Bool) {
        self.allowAssetRedirect = allowAssetRedirect
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard allowAssetRedirect, redirects < 2, let url = request.url,
              PrivateUpdate.allowedPublicDownloadURL(url) else {
            completionHandler(nil)
            return
        }
        redirects += 1
        var sanitized = URLRequest(url: url)
        sanitized.httpMethod = "GET"
        completionHandler(sanitized)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                          ? .performDefaultHandling : .rejectProtectionSpace, nil)
    }
}
