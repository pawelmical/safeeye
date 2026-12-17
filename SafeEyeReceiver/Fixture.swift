import AppKit

enum Fixture {
    static let prefix = "https://example.invalid/"
    static func sample(_ serial: Int, mixed: Bool) -> (String,[String:Data]) {
        let variant = mixed ? serial % 5 : 0
        let text = (variant >= 3 ? prefix : "") + "SafeEye-\(serial)"
        var types = ["public.utf8-plain-text":Data(text.utf8)]
        switch variant {
        case 1: types["public.html"] = Data("<p><strong>\(text)</strong></p>".utf8)
        case 2:
            types["public.html"] = Data("<pre><span data-token=\"word\">\(text)</span></pre>".utf8)
            types["public.utf16-external-plain-text"] = text.data(using:.utf16)
        case 3:
            types["public.url"] = Data(text.utf8)
            types["public.url-name"] = Data("Documentation".utf8)
        case 4: types["public.html"] = Data("<a href=\"\(text)\">\(text)</a>".utf8)
        default: break
        }
        return (text,types)
    }

    @MainActor static func write(_ board: NSPasteboard, types: [String:Data]) -> Int? {
        let item = NSPasteboardItem()
        for (key,value) in types {
            guard item.setData(value,forType:.init(key)) else { return nil }
        }
        board.clearContents()
        guard board.writeObjects([item]) else { return nil }
        let version = board.changeCount
        guard let items = board.pasteboardItems, items.count == 1, items[0].types.count == types.count,
              types.allSatisfy({ items[0].data(forType:.init($0.key)) == $0.value }),
              board.changeCount == version else { return nil }
        return version
    }

    @MainActor static func version(_ board: NSPasteboard, expected: String) -> Int? {
        let version = board.changeCount
        guard let items = board.pasteboardItems, items.count == 1, items[0].types == [.string],
              items[0].data(forType:.string) == Data(expected.utf8),
              board.changeCount == version else { return nil }
        return version
    }
}
