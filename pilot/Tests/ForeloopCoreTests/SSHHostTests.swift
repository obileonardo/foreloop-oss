import ForeloopCore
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
