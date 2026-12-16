import AppKit

@main
struct FixtureChecks {
    @MainActor static func main() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        precondition(board.setString("SafeEye-1",forType:.string))
        let version = Fixture.version(board,expected:"SafeEye-1")
        precondition(version == board.changeCount)
        board.clearContents()
        precondition(board.setString("different",forType:.string))
        precondition(Fixture.version(board,expected:"SafeEye-1") == nil)
        precondition(board.changeCount != version)
        print("PASS fixture replacement before selection and generation drift")
    }
}
