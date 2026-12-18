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
        for id in 1...7 {
            let (value,types) = Fixture.sample(id,mixed:true)
            guard let stamp = Fixture.write(board,types:types), board.changeCount == stamp,
                  board.string(forType:.string) == value else {
                print("FAIL native receiver layout",id)
                exit(1)
            }
        }
        print("PASS seven receiver layouts on a private pasteboard")
        print("PASS fixture replacement before selection and generation drift")
    }
}
