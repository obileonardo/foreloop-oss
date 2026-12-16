import ForeloopCore
import Foundation
import Testing

@Test func sshOnlyAcceptsDestinationsAndPortNumbers() {
    #expect(SSHHost("dev@build.local:2200")?.arguments == ["-p", "2200", "--", "dev@build.local"])
    #expect(SSHHost(" [::1] ")?.arguments == ["--", "::1"])
    #expect(SSHHost("lab")?.arguments == ["--", "lab"])
    for input in ["", "-test", "@lab", "lab@", "me:pw@host", "host:0", "me@-host", "a b", "a\nb",
                  "a:65536", "host:22:23", "a@b@c", "host;echo", "host/path", "a[::]", "[not-ip]", "*.dev"] {
        #expect(SSHHost(input) == nil)
    }
}

@Test func sshAliasDiscoveryDoesNotResolveConfigOrOfferPatterns() {
    let config = """
      Host=build staging !excluded *.internal # note
      HostName example.test
      Match all
      Include other
      hOSt Build
      HOST   =   prod
      Host *
    """
    #expect(SSHHost.aliases(in: config).map(\.id) == ["build", "staging", "prod"])
}

@Test func sshAliasesComeFromIncludedAndLinkedFiles() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-ssh-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let ssh = root.appendingPathComponent("ssh"), dotfiles = root.appendingPathComponent("my dotfiles")
    for folder in [ssh.appendingPathComponent("conf.d"), dotfiles] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    func write(_ text: String, _ url: URL) throws { try Data(text.utf8).write(to: url) }
    // The config itself is a link, as dotfile managers leave it, and a relative Include still starts from its own folder.
    try write("""
      Include conf.d/*.conf "\(dotfiles.path)/extra" missing
      Host first
        Include only-for-first
      Match exec "true"
        Include only-for-first
      Host *
        Include last
    """, dotfiles.appendingPathComponent("config"))
    try FileManager.default.createSymbolicLink(at: ssh.appendingPathComponent("config"), withDestinationURL: dotfiles.appendingPathComponent("config"))
    try write("Host beta", ssh.appendingPathComponent("conf.d/20.conf"))
    try write("Host alpha *.internal\nInclude conf.d/20.conf", ssh.appendingPathComponent("conf.d/10.conf"))
    try write("host=gamma FIRST", dotfiles.appendingPathComponent("extra"))
    try write("Host hidden", ssh.appendingPathComponent("only-for-first"))
    // A file that includes itself ends.
    try write("Include last\nHost omega", ssh.appendingPathComponent("last"))
    let config = ssh.appendingPathComponent("config")
    #expect(SSHHost.aliases(inFile: config).map(\.id) == ["alpha", "beta", "gamma", "FIRST", "omega"])
    #expect(SSHHost.aliases(inFile: ssh.appendingPathComponent("conf.d")).isEmpty)
}
