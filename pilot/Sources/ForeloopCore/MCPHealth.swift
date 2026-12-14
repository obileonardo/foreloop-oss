import Foundation

public enum MCPHealth {
    public enum Status: String, Sendable, Error {
        case connected = "Connected"
        case auth = "Authentication required"
        case disabled = "Disabled"
        case trust = "Provider approval required"
        case unchecked = "Provider did not check this server"
        case timeout = "Connection timed out"
        case socket = "Could not reach the server"
        case tls = "TLS verification failed"
        case redirected = "Server requested a redirect"
        case expired = "Session or endpoint unavailable"
        case invalid = "Invalid MCP response"
        case incompatible = "Unsupported MCP protocol version"
        case busy = "Server busy"
        case failed = "Connection failed"
    }

    public struct Report: Equatable, Sendable {
        public let status: Status
        public let step: String
        public let at: Date
        public var redactedLog: String { "\(at.ISO8601Format())  \(step)  \(status.rawValue)" }

        init(_ status: Status, _ step: String) {
            self.status = status
            self.step = step
            self.at = .now
        }
    }

    /// Only conventional MCP paths are eligible for a credential-free probe. Some configurations put
    /// account secrets in the URL path, user information or query. Such URLs stay with the provider.
    public static func endpoint(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              host.range(of: #"^[A-Za-z0-9.\[\]:-]+$"#, options: .regularExpression) != nil,
              SafetyGuards.redactSecrets(in: host) == host,
              parts.port.map({ (1...65535).contains($0) }) ?? true,
              ["", "/", "/mcp", "/mcp/", "/api/mcp", "/api/mcp/", "/v1/mcp", "/mcp/v1"].contains(parts.percentEncodedPath)
        else { return nil }
        let local = ["localhost", "[::1]", "::1", "127.0.0.1"].contains(host.lowercased())
        guard parts.scheme == "https" || (parts.scheme == "http" && local) else { return nil }
        return parts.url
    }

    /// Claude checks one named server using its own approval and credential stores. Its stdout can
    /// contain raw command arguments and URLs, so only an exact, recognized status line leaves here.
    public static func claude(binary: String, name: String, project: URL) async -> Report {
        let source = "Claude Code / mcp get"
        guard MCPInventory.isCodexOverrideName(name),
              let folder = ProjectRegistry.existingFolder(project) else { return Report(.unchecked, source) }
        return await Task.detached(priority: .utility) {
            guard let data = UsageCommand.run(binary: binary, arguments: ["mcp", "get", name],
                                              timeout: 8, directory: folder) else { return Report(.unchecked, source) }
            return Report(claudeStatus(data), source)
        }.value
    }

    static func claudeStatus(_ data: Data) -> Status {
        let output = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        let lines = output.compactMap { line -> String? in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("Status:") else { return nil }
            return text.dropFirst("Status:".count).trimmingCharacters(in: .whitespaces)
        }
        guard lines.count == 1, let line = lines.first else { return .unchecked }
        switch line {
        case "✔ Connected", "✓ Connected", "Connected": return .connected
        case "⚠ Needs authentication", "Needs authentication", "Needs Authentication", "! Needs authentication": return .auth
        case "⏸ Pending approval", "Pending approval": return .trust
        case "✘ Connection error", "Connection error", "✘ Failed to connect", "✗ Failed to connect", "Failed to connect":
            // Only classify known error codes. A server can put credentials or arbitrary prose on the Issue line.
            guard let issue = output.map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { $0.hasPrefix("Issue:") })
            else { return .failed }
            let detail = issue.dropFirst("Issue:".count).trimmingCharacters(in: .whitespaces)
            if detail.range(of: #"^(?:HTTP(?: status)? )?(?:401|403)\b"#, options: .regularExpression) != nil { return .auth }
            if detail.range(of: #"^(?:ECONNREFUSED|ECONNRESET|ENOTFOUND|EHOSTUNREACH)\b"#, options: .regularExpression) != nil { return .socket }
            if detail.range(of: #"^(?:ETIMEDOUT|HTTP 408|HTTP 504)\b"#, options: .regularExpression) != nil { return .timeout }
            return .failed
        case "○ Disabled", "Disabled", "⏸ Disabled": return .disabled
        default: return .unchecked
        }
    }
}

/// A separate, anonymous Streamable HTTP diagnostic session. A health check on an open
/// session sends ping. Reconnect closes only this session and performs a new negotiation.
public actor MCPHealthConnection {
    private let endpoint: URL
    private let client: URLSession
    private var version: String?
    private var sessionID: String?
    private var initialized = false
    private var running = false
    private var closed = false
    private static let versions = ["2025-11-25", "2025-06-18", "2025-03-26"]

    public init?(endpoint: URL) {
        guard MCPHealth.endpoint(endpoint.absoluteString) == endpoint else { return nil }
        self.endpoint = endpoint
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 5
        client = URLSession(configuration: config, delegate: DiagnosticDelegate(), delegateQueue: nil)
    }

    public func check(reconnect: Bool = false) async -> MCPHealth.Report {
        guard !running, !closed else { return .init(.busy, "Foreloop anonymous MCP") }
        running = true
        let report = await probe(reconnect: reconnect)
        running = false
        if closed {
            await release()
            client.invalidateAndCancel()
        }
        return report
    }

    private func probe(reconnect: Bool) async -> MCPHealth.Report {
        var step = "Foreloop anonymous MCP / initialize"
        do {
            if reconnect || (!initialized && version != nil) { await release() }
            if !initialized {
                let params: [String: Any] = ["protocolVersion": Self.versions[0], "capabilities": [:],
                                              "clientInfo": ["name": "Foreloop Diagnostics", "version": "1"]]
                let (body, session) = try await rpc(method: "initialize", params: params, id: 1)
                guard let result = body?["result"] as? [String: Any],
                      result["capabilities"] is [String: Any], let server = result["serverInfo"] as? [String: Any],
                      server["name"] is String, server["version"] is String,
                      let negotiated = result["protocolVersion"] as? String else { throw MCPHealth.Status.invalid }
                guard Self.versions.contains(negotiated) else { throw MCPHealth.Status.incompatible }
                version = negotiated
                sessionID = session
                step = "Foreloop anonymous MCP / initialized"
                _ = try await rpc(method: "notifications/initialized", params: nil, id: nil)
                initialized = true
            }
            step = "Foreloop anonymous MCP / ping"
            let (reply, _) = try await rpc(method: "ping", params: nil, id: 2)
            guard reply?["result"] is [String: Any] else { throw MCPHealth.Status.invalid }
            return .init(.connected, step)
        } catch {
            let status = Self.status(error)
            if status == .expired { version = nil; sessionID = nil; initialized = false }
            return .init(status, step)
        }
    }

    public func close() async {
        guard !closed else { return }
        closed = true
        guard !running else { return }
        await release()
        client.invalidateAndCancel()
    }

    private func release() async {
        defer { version = nil; sessionID = nil; initialized = false }
        guard sessionID != nil else { return }
        let request = request(verb: "DELETE")
        if let (bytes, _) = try? await client.bytes(for: request) { bytes.task.cancel() }
    }

    private func request(verb: String) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = verb
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let version { request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version") }
        if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "MCP-Session-Id") }
        return request
    }

    private func rpc(method: String, params: [String: Any]?, id: Int?) async throws -> ([String: Any]?, String?) {
        guard !closed else { throw CancellationError() }
        var packet: [String: Any] = ["jsonrpc": "2.0", "method": method]
        packet["id"] = id
        packet["params"] = params
        var request = request(verb: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: packet)
        let (bytes, response) = try await client.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let response = response as? HTTPURLResponse else { throw MCPHealth.Status.invalid }
        switch response.statusCode {
        case 200, 202: break
        case 300...399: throw MCPHealth.Status.redirected
        case 401, 403: throw MCPHealth.Status.auth
        case 404, 410: throw MCPHealth.Status.expired
        case 429, 503: throw MCPHealth.Status.busy
        default: throw MCPHealth.Status.failed
        }
        guard let id else {
            guard response.statusCode == 202 else { throw MCPHealth.Status.invalid }
            return (nil, nil)
        }
        guard response.statusCode == 200 else { throw MCPHealth.Status.invalid }
        let session = response.value(forHTTPHeaderField: "MCP-Session-Id")
        if let session, session.isEmpty || session.utf8.count > 1024 || !session.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) {
            throw MCPHealth.Status.invalid
        }
        let isStream = response.mimeType == "text/event-stream"
        guard isStream || response.mimeType == "application/json" else { throw MCPHealth.Status.invalid }
        var buffer = Data()
        var count = 0
        var event = [Data]()
        for try await byte in bytes {
            count += 1
            guard count <= 131_072 else { throw MCPHealth.Status.invalid }
            if isStream && byte == 10 {
                if buffer.last == 13 { buffer.removeLast() }
                if buffer.isEmpty {
                    if let reply = Self.object(Data(event.joined(separator: [10])), id: id) { return (reply, session) }
                    event.removeAll(keepingCapacity: true)
                } else if buffer.starts(with: "data:".utf8) {
                    event.append(buffer.dropFirst(5).drop(while: { $0 == 32 }))
                }
                buffer.removeAll(keepingCapacity: true)
            } else { buffer.append(byte) }
        }
        guard !isStream, let object = Self.object(buffer, id: id) else { throw MCPHealth.Status.invalid }
        return (object, session)
    }

    private static func object(_ data: Data, id: Int) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["jsonrpc"] as? String == "2.0", let replyID = object["id"] as? NSNumber,
              CFGetTypeID(replyID) != CFBooleanGetTypeID(), replyID == NSNumber(value: id),
              object["error"] == nil else { return nil }
        return object
    }

    private static func status(_ error: Error) -> MCPHealth.Status {
        if let status = error as? MCPHealth.Status { return status }
        switch (error as? URLError)?.code {
        case .timedOut: return .timeout
        case .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed: return .socket
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: return .tls
        default: return .failed
        }
    }
}

private final class DiagnosticDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                          ? .performDefaultHandling : .rejectProtectionSpace, nil)
    }
}
