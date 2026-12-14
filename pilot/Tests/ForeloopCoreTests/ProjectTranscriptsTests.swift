import ForeloopCore
import Foundation
import Testing

@Test func transcriptsKeepConversationTextAndRedactSecretsBeforeSaving() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-transcripts-\(UUID())", isDirectory: true)
    let project = folder.appendingPathComponent("project", isDirectory: true)
    let other = folder.appendingPathComponent("other", isDirectory: true)
    for dir in [project, other] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appendingPathComponent("local-session.jsonl")
    try """
    {"type":"user","message":{"content":"Review the design."}}
    {"type":"assistant","message":{"content":[{"type":"text","text":"Use the selected layout."},{"type":"tool_use","input":"internal tool data"}]}}
    {"type":"user","isMeta":true,"message":{"content":"internal metadata"}}
    {"type":"item.completed","item":{"type":"agent_message","text":"Keep the existing session."}}
    {"type":"message","role":"assistant","content":" More.","delta":true}
    {"type":"message","role":"user","content":"FIXTURE_TOKEN=secret-transcript-fixture"}
    """.write(to: source, atomically: true, encoding: .utf8)
    let preview = try ProjectTranscripts.preview(file: source, platform: "Codex")
    #expect(preview.text.contains("Review the design."))
    #expect(preview.text.contains("Keep the existing session. More."))
    #expect(!preview.text.contains("secret-transcript-fixture"))
    #expect(!preview.text.contains("internal tool data"))
    #expect(!preview.text.contains("internal metadata"))
    try ProjectTranscripts.save(preview, in: project)
    try ProjectTranscripts.save(preview, in: project)
    let reopened = try ProjectTranscripts.sessions(in: project)
    #expect(reopened == [preview])
    #expect(try ProjectTranscripts.sessions(in: other).isEmpty)
    let settings = project.appendingPathComponent(".foreloop/transcripts/.gitignore")
    #expect(try String(contentsOf: settings, encoding: .utf8) == "*\n!.gitignore\n")
}

@Test func transcriptPreviewRejectsASensitiveAliasAndRemovesPrivateKeyMaterial() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-transcript-link-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appendingPathComponent("sample.md")
    let alias = folder.appendingPathComponent(".env.jsonl")
    try """
    # Session
    -----BEGIN PRIVATE KEY-----
    private-key-fixture
    -----END PRIVATE KEY-----
    """.write(to: source, atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
    #expect(throws: ProjectTranscripts.ImportError.unavailable) { try ProjectTranscripts.preview(file: alias, platform: "Gemini") }
    let preview = try ProjectTranscripts.preview(file: source, platform: "Gemini")
    #expect(!preview.text.contains("private-key-fixture"))
    #expect(preview.text.contains("[REDACTED_PRIVATE_KEY]"))
}
