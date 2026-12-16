import ForeloopCore
import Testing

@Test(arguments: [
    ("??", GitFileState.new), ("A", .new), ("AM", .new),
    ("M", .changed), ("MM", .changed), ("T", .changed), (" M", .changed),
    ("D", .deleted), ("AD", .deleted), ("MD", .deleted),
    ("UU", .conflict), ("AA", .conflict), ("DD", .conflict), ("DU", .conflict), ("UD", .conflict),
])
func gitCodesReadAsOneWord(code: String, state: GitFileState) {
    #expect(GitFileState(code: code) == state)
}
