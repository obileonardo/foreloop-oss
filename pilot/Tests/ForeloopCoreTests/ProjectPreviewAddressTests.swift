import ForeloopCore
import Foundation
import Testing

@Test func previewAcceptsAnExplicitLocalServerAndFollowsOnlyItsOrigin() throws {
    let server = try #require(ProjectPreviewAddress("  localhost:5173/start  "))
    #expect(server.url.absoluteString == "http://localhost:5173/start")
    #expect(ProjectPreviewAddress("http://127.0.0.1:3000") != nil)
    #expect(ProjectPreviewAddress("https://[::1]:4000/") != nil)
    let canonical = try #require(URL(string: "http://localhost/page"))
    let standardPort = try #require(ProjectPreviewAddress("localhost:80"))
    #expect(standardPort.allows(canonical))
    #expect(!server.allows(canonical))
    #expect(server.allows(try #require(URL(string: "http://localhost:5173/settings?panel=theme#icons"))))
    for string in ["http://localhost:5174/", "https://localhost:5173/", "http://127.0.0.1:5173/"] {
        let url = try #require(URL(string: string))
        #expect(!server.allows(url))
    }
}

@Test func previewRejectsAmbiguousHostsCredentialsAndNonWebSchemes() {
    for string in ["https://example.com:443", "https://localhost.example.com:8080",
                   "http://127.0.0.1:8000@example.com/", "http://me@localhost:8080",
                   "http://localhost:0/", "localhost:65536", "localhost", "file:///tmp/index.html",
                   "http://127.1:8080", "http://localhost:80\\@example.org", "ftp://localhost:21",
                   "http://localhost%2eexample.com:3000/", "javascript:alert(1)"] {
        #expect(ProjectPreviewAddress(string) == nil)
    }
}
