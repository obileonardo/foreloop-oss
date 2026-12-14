import ForeloopCore
import Foundation
import Testing

@Test func customSpaceKeepsArgumentsAndRejectsCredentials() throws {
    var draft = CustomSpace()
    draft.name = "  Local CLI  "
    draft.executable = "/bin/zsh"
    draft.arguments = ["-f", "words with spaces", "literal $HOME"]
    let space = try draft.validated()
    #expect(space.name == "Local CLI")
    #expect(space.definition(slot: 9).launchArguments == draft.arguments)
    #expect(space.definition(slot: 9).id == space.spaceID)
    draft.arguments = ["--api-key", "fixture-value"]
    #expect(throws: CustomSpace.ValidationError.self) { try draft.validated() }
    draft.arguments = []
    draft.executable = "/not-an-installed-cli"
    #expect(throws: CustomSpace.ValidationError.self) { try draft.validated() }
}
