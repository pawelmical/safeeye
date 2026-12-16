import AppKit
import CryptoKit

struct ClipboardSnapshot: Sendable {
    enum Failure: Error { case changed, incomplete, unsupported }
    struct Stamp: Equatable, Sendable {
        let version: Int
        let digest: Data
        let bytes: Int
        let canReplay: Bool
    }
    private static let maximum = 1_048_576
    private static let plain = ["public.utf8-plain-text","public.utf16-plain-text","public.utf16-external-plain-text"]
    private static let rich = ["public.html","public.rtf"]
    let stamp: Stamp
    private let strings: [String]
    private let problem: String?

    @MainActor static func capture(_ board: NSPasteboard, version: Int) throws -> Self {
        guard board.changeCount == version else { throw Failure.changed }
        guard let source = board.pasteboardItems, !source.isEmpty, source.count <= 16 else { throw Failure.incomplete }
        var remaining = maximum
        var items = [[String:Data]]()
        for item in source {
            let types = item.types
            guard (1...16).contains(types.count) else { throw Failure.incomplete }
            var representations = [String:Data]()
            for type in types {
                let key = type.rawValue
                // Never resolve file URLs, attachments, promises or opaque providers.
                guard plain.contains(key) || rich.contains(key) else {
                    representations[key] = Data()
                    continue
                }
                guard let data = item.data(forType:type), data.count <= remaining else { throw Failure.incomplete }
                remaining -= data.count
                representations[key] = data
            }
            items.append(representations)
        }
        let snapshot = Self(version:version,items:items)
        guard board.changeCount == version else { throw Failure.changed }
        return snapshot
    }

    init(version: Int, items: [[String:Data]]) {
        var hash = SHA256()
        func append(_ bytes: Data) {
            withUnsafeBytes(of: UInt64(bytes.count).bigEndian) { hash.update(data:Data($0)) }
            hash.update(data:bytes)
        }
        var issue: String?
        var texts = [String]()
        var size = 0
        var complete = !items.isEmpty && items.count <= 16
        var combined = [String]()
        for item in items.prefix(16) {
            guard (1...16).contains(item.count) else { complete = false; continue }
            append(Data([UInt8(item.count)]))
            var plainValue: String?
            for key in item.keys.sorted() {
                let bytes = item[key]!
                guard bytes.count <= Self.maximum - size else { complete = false; continue }
                size += bytes.count
                append(Data(key.utf8)); append(bytes)
                guard Self.plain.contains(key) || Self.rich.contains(key) else {
                    issue = "Unsupported clipboard content"
                    complete = false
                    continue
                }
                if key == "public.utf16-external-plain-text" && !bytes.starts(with:[0xff,0xfe]) && !bytes.starts(with:[0xfe,0xff]) ||
                   key == "public.utf16-plain-text" && bytes.starts(with:[0xfe,0xff]) {
                    complete = false
                    continue
                }
                let encoding: String.Encoding = switch key {
                case "public.utf16-external-plain-text": .utf16
                case "public.utf16-plain-text": .utf16LittleEndian
                default: .utf8
                }
                guard let text = String(data:bytes,encoding:encoding), !text.utf8.contains(0) else {
                    complete = false
                    continue
                }
                texts.append(text)
                if Self.rich.contains(key) {
                    // Never render untrusted markup or resolve resources.
                    issue = "Formatted content requires review"
                } else if let plainValue, !plainValue.utf8.elementsEqual(text.utf8) {
                    issue = "Different clipboard representations"
                } else { plainValue = text }
            }
            if let plainValue { combined.append(plainValue) }
        }
        if combined.count > 1 {
            texts.append(combined.joined(separator:"\n"))
            texts.append(combined.joined())
        }
        if !complete || texts.isEmpty { issue = issue ?? "Incomplete scan" }
        strings = texts
        problem = issue
        stamp = Stamp(version:version,digest:Data(hash.finalize()),bytes:size,canReplay:complete && !texts.isEmpty)
    }

    func inspect(vault: Protected, ai: Bool) async -> Finding? {
        var pending: Finding?
        for text in strings {
            guard !Task.isCancelled else { return nil }
            let finding = Scanner.scan(text,vault:vault)
            if finding.verdict == .block { return finding }
            if finding.verdict == .review { pending = pending ?? finding }
        }
        guard !Task.isCancelled else { return nil }
        if let pending {
            let result = await Intelligence.refine(pending,enabled:ai)
            if result.verdict == .block || problem == nil { return result }
        }
        if let problem { return Finding(verdict:.review,category:problem,method:"Clipboard inspection") }
        return Finding(verdict:.allow,category:"Plain text",method:"Local scan")
    }
}
