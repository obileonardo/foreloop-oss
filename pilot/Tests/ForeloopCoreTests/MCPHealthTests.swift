import Foundation
import Testing
@testable import ForeloopCore

@Test func mcpHealthKeepsCredentialsAndArbitraryDestinationsOutOfReports() async throws {
    for value in ["https://person:password@example.test/mcp", "https://example.test/mcp?code=secret",
                  "https://example.test/mcp#secret", "https://example.test/private-account-token",
                  "http://public.example.test/mcp", "file:///etc/hosts"] {
        #expect(MCPHealth.endpoint(value) == nil)
    }
    #expect(MCPHealth.endpoint("https://mcp.example.test/mcp") != nil)
    #expect(!MCPInventory.isCodexOverrideName("catalog\n"))
    #expect(MCPHealth.claudeStatus(Data("Status: Connected-ish\n".utf8)) == .unchecked)
    #expect(MCPHealth.claudeStatus(Data("Status: ✓ Connected\nStatus: Failed to connect\n".utf8)) == .unchecked)
    #expect(MCPHealth.claudeStatus(Data("  Status: ⏸ Pending approval\n".utf8)) == .trust)
    #expect(MCPHealth.claudeStatus(Data("  Status: ✔ Connected\n".utf8)) == .connected)
    #expect(MCPHealth.claudeStatus(Data("Status: ! Needs authentication\n".utf8)) == .auth)
    #expect(MCPHealth.claudeStatus(Data("Status: ✘ Failed to connect\nIssue: ECONNREFUSED private detail\n".utf8)) == .socket)
    #expect(MCPHealth.claudeStatus(Data("Status: ✘ Failed to connect\nIssue: HTTP 403 private detail\n".utf8)) == .auth)
    let root = URL.temporaryDirectory.appendingPathComponent("mcp-cli-proof-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let cli = root.appendingPathComponent("fixture-provider")
    let source = """
    #!/bin/sh
    test "$1" = mcp && test "$2" = get && test "$3" = catalog && test -f fixture-provider || exit 9
    echo '  Status: ✓ Connected'
    echo '  Authorization: private-fixture'
    """
    try source.write(to: cli, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    let report = await MCPHealth.claude(binary: cli.path, name: "catalog", project: root)
    #expect(report.status == .connected)
    #expect(!report.redactedLog.contains("private-fixture"))
    let invalid = await MCPHealth.claude(binary: cli.path, name: "--help", project: root)
    #expect(invalid.status == .unchecked)
}

@Test func mcpHealthNegotiatesPingsAndReconnectsOverLoopback() async throws {
    let root = URL.temporaryDirectory.appendingPathComponent("mcp-http-proof-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let address = root.appendingPathComponent("port")
    let journal = root.appendingPathComponent("events")
    let fixture = Process()
    fixture.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    fixture.arguments = ["-I", "-c", #"""
    import http.server, json, pathlib, select, sys
    port, log = map(pathlib.Path, sys.argv[1:])
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args): pass
        def respond(self, status, body=b'', kind='application/json', extra=None):
            self.send_response(status)
            self.send_header('Content-Type', kind)
            self.send_header('Content-Length', str(len(body)))
            for k, v in (extra or {}).items(): self.send_header(k, v)
            self.end_headers()
            self.wfile.write(body)
        def record(self, event):
            with log.open('a') as f: f.write(event + '\n')
        def do_DELETE(self):
            self.record('delete/' + str(self.headers.get('Mcp-Session-Id')))
            self.respond(200)
        def do_POST(self):
            if self.path == '/api/mcp': return self.respond(401, extra={'WWW-Authenticate':'Basic realm="fixture"'})
            if self.path == '/mcp/v1': return self.respond(302, extra={'Location':'/mcp'})
            if self.path == '/v1/mcp': return self.respond(200, b'{"ok":true}')
            msg = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
            method = msg['method']
            self.record(method)
            assert 'Authorization' not in self.headers and 'Cookie' not in self.headers
            if method == 'initialize':
                result = {'protocolVersion': '2025-06-18', 'serverInfo': {'name':'fixture','version':'1'}, 'capabilities':{}}
                packet = json.dumps({'jsonrpc':'2.0','id':msg['id'],'result':result}).encode()
                self.respond(200, packet, extra={'Mcp-Session-Id':'synthetic-private-session','Set-Cookie':'token=never-send'})
            else:
                assert self.headers['Mcp-Session-Id'] == 'synthetic-private-session'
                assert self.headers['MCP-Protocol-Version'] == '2025-06-18'
                if method == 'notifications/initialized': return self.respond(202)
                packet = json.dumps({'jsonrpc':'2.0','id':msg['id'],'result':{}}).encode()
                self.respond(200, b'event: message\r\ndata: ' + packet + b'\r\n\r\n', 'text/event-stream')
    with http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
        port.write_text(str(server.server_port))
        # EOF on the parent pipe ends the fixture even if the test runner disappears.
        while sys.stdin not in select.select([sys.stdin, server], [], [])[0]:
            server.handle_request()
    """#, address.path, journal.path]
    let lifetime = Pipe()
    fixture.standardInput = lifetime
    fixture.standardOutput = FileHandle.nullDevice
    fixture.standardError = FileHandle.nullDevice
    try fixture.run()
    defer {
        if fixture.isRunning {
            try? lifetime.fileHandleForWriting.close()
            fixture.terminate()
        }
    }
    var port: Int?
    for _ in 0..<100 {
        if let value = try? String(contentsOf: address, encoding: .utf8), let result = Int(value) { port = result; break }
        guard fixture.isRunning else { break }
        try await Task.sleep(for: .milliseconds(40))
    }
    let actualPort = try #require(port, "The loopback fixture could not start")
    func client(_ path: String) throws -> MCPHealthConnection {
        let address = try #require(URL(string: "http://127.0.0.1:\(actualPort)/" + path))
        return try #require(MCPHealthConnection(endpoint: address))
    }
    let session = try client("mcp")
    let first = await session.check()
    #expect(first.status == .connected)
    #expect(!first.redactedLog.contains("synthetic-private-session"))
    #expect(await session.check().status == .connected)
    #expect(await session.check(reconnect: true).status == .connected)
    await session.close()
    let events = try String(contentsOf: journal, encoding: .utf8).split(separator: "\n")
    #expect(events == ["initialize","notifications/initialized","ping","ping","delete/synthetic-private-session",
                       "initialize","notifications/initialized","ping","delete/synthetic-private-session"])
    for (path, expected): (String, MCPHealth.Status) in [("api/mcp", .auth), ("mcp/v1", .redirected), ("v1/mcp", .invalid)] {
        let other = try client(path)
        #expect(await other.check().status == expected)
        await other.close()
    }

    // Bound shutdown without blocking a Swift Testing worker in Process.waitUntilExit().
    try lifetime.fileHandleForWriting.close()
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while fixture.isRunning && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(!fixture.isRunning, "The loopback test server did not exit after its input closed")
    #expect(fixture.terminationStatus == 0)
}
