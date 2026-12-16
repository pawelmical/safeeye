import AppKit

enum Fixture {
    @MainActor static func version(_ board: NSPasteboard, expected: String) -> Int? {
        let version = board.changeCount
        guard let items = board.pasteboardItems, items.count == 1, items[0].types == [.string],
              items[0].data(forType:.string) == Data(expected.utf8),
              board.changeCount == version else { return nil }
        return version
    }
}
