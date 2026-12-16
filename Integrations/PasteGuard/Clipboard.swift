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
    struct Assessment: Sendable {
        let finding: Finding
        // Only a stamp crosses the decision UI, never the clipboard text.
        var plainCopy: Stamp? = nil
    }
    private static let maximum = 1_048_576
    private static let plain = ["public.utf8-plain-text","public.utf16-plain-text","public.utf16-external-plain-text"]
    private static let rich = ["public.html","public.rtf"]
    let stamp: Stamp
    private let strings: [String]
    private let formatted: [(raw: String, plain: String?)]
    private let problem: String?
    private let plainCopyText: String?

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
        var rtf = [(String,String?)]()
        var size = 0
        var complete = !items.isEmpty && items.count <= 16
        var combined = [String]()
        var copy: String?
        for item in items.prefix(16) {
            guard (1...16).contains(item.count) else { complete = false; continue }
            append(Data([UInt8(item.count)]))
            var plainValue: String?
            var rtfValue: String?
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
                if key == "public.rtf" {
                    rtfValue = text
                    texts.append(text)
                } else if key == "public.html" {
                    // Never render untrusted markup or resolve resources.
                    texts.append(text)
                    issue = "Formatted content requires review"
                } else if let plainValue, !plainValue.utf8.elementsEqual(text.utf8) {
                    texts.append(text)
                    issue = "Different clipboard representations"
                } else if plainValue == nil {
                    texts.append(text)
                    plainValue = text
                }
            }
            if let rtfValue { rtf.append((rtfValue,plainValue)) }
            if let plainValue {
                combined.append(plainValue)
                // Never strip password-manager or clipboard privacy markers.
                if items.count == 1, !plainValue.isEmpty,
                   item["public.utf8-plain-text"] == Data(plainValue.utf8),
                   !item.keys.contains(where: {
                       let name = $0.lowercased()
                       return name.hasPrefix("org.nspasteboard.") || name.contains("concealed")
                           || name.contains("transient") || name.contains("password")
                   }) {
                    copy = plainValue
                }
            }
        }
        if combined.count > 1 {
            texts.append(combined.joined(separator:"\n"))
            texts.append(combined.joined())
        }
        if !complete || texts.isEmpty { issue = issue ?? "Incomplete scan" }
        strings = texts
        plainCopyText = copy
        formatted = rtf
        problem = issue
        stamp = Stamp(version:version,digest:Data(hash.finalize()),bytes:size,canReplay:complete && !texts.isEmpty)
    }

    @MainActor func copyPlain(to board: NSPasteboard, authorized: Stamp?) -> Bool {
        guard authorized == stamp, !stamp.canReplay, let plainCopyText,
              board.changeCount == stamp.version else { return false }
        let generation = board.clearContents()
        return board.changeCount == generation && board.setString(plainCopyText,forType:.string)
    }

    func inspect(vault: Protected, ai: Bool) async -> Assessment? {
        var pending: Finding?
        var issue = problem
        var candidates = strings
        for pair in formatted {
            guard !Task.isCancelled else { return nil }
            guard let decoded = SimpleRTF.decode(pair.raw) else {
                issue = issue ?? "Formatted content requires review"
                continue
            }
            if pair.plain?.utf8.elementsEqual(decoded.utf8) != true {
                candidates.append(decoded)
                issue = issue ?? "Different clipboard representations"
            }
        }
        for text in candidates {
            guard !Task.isCancelled else { return nil }
            let finding = Scanner.scan(text,vault:vault)
            if finding.verdict == .block { return Assessment(finding:finding) }
            if finding.verdict == .review { pending = pending ?? finding }
        }
        guard !Task.isCancelled else { return nil }
        if let pending {
            let result = await Intelligence.refine(pending,enabled:ai)
            if result.verdict == .block || issue == nil { return Assessment(finding:result) }
        }
        if let issue {
            let eligible = !stamp.canReplay && plainCopyText != nil && pending == nil
            return Assessment(finding:Finding(verdict:.review,category:issue,method:"Clipboard inspection"),
                              plainCopy:eligible ? stamp : nil)
        }
        return Assessment(finding:Finding(verdict:.allow,category:"Plain text",method:"Local scan"))
    }
}

/// Bounded, non-rendering reader for text-only Cocoa RTF. Unknown destinations,
/// fields, attachments, binary runs and ambiguous encodings stay under review.
private enum SimpleRTF {
    private static let layout: Set<String> = [
        "ansi","CocoaLigature","cocoartf","cocoatextscaling","cocoaplatform","deff","deflang",
        "f","fs","cf","cb","highlight","cbpat","chcbpat","chshdng","chcfpat",
        "pard","plain","tx","pardirnatural","partightenfactor","ltrpar","rtlpar",
        "ltrch","rtlch","ql","qr","qj","qc","fi","li","ri","sa","sb","sl","slmult",
        "b","i","ul","ulnone","ulc","strike","expnd","expndtw","kerning",
        "outl","strokewidth","strokec","nosupersub","super","sub","lang"
    ]
    private static let tableWords: Set<String> = [
        "fnil","froman","fswiss","fmodern","fscript","fdecor","ftech","fbidi","fcharset",
        "fprq","red","green","blue","c","cssrgb","csgenericrgb","csgenericgray",
        "csgray","csdisplaypthree","cname","csgenericgraygamma","csgraysrgb","csrgb"
    ]

    static func decode(_ source: String) -> String? {
        guard source.utf8.count <= 131072, source.hasPrefix("{\\rtf1\\") else { return nil }
        let bytes = Array(source.utf8)
        var units = [UInt16]()
        var stack = [(table:Bool, skip:Int)]()
        var table = false, skip = 1, i = 0
        while i < bytes.count {
            let b = bytes[i]
            i += 1
            switch b {
            case 123:
                guard stack.count < 24 else { return nil }
                stack.append((table,skip))
            case 125:
                guard let parent = stack.popLast() else { return nil }
                (table,skip) = parent
                if stack.isEmpty && i != bytes.count { return nil }
            case 10,13: continue
            case 92:
                guard i < bytes.count else { return nil }
                let c = bytes[i]
                if [92,123,125,10,13].contains(c) {
                    if !table { units.append(c == 13 ? 10 : UInt16(c)) }
                    i += 1
                    continue
                }
                if c == 42 {
                    guard bytes[i...].starts(with:"*\\expandedcolortbl".utf8) else { return nil }
                    i += 1
                    continue
                }
                if c == 39 {
                    guard i+2 < bytes.count,
                          let hex = UInt8(String(decoding:bytes[i+1...i+2],as:UTF8.self),radix:16),
                          hex >= 32, let decoded = String(data:Data([hex]),encoding:.windowsCP1252)
                    else { return nil }
                    if !table { units.append(contentsOf:decoded.utf16) }
                    i += 3
                    continue
                }
                let start = i
                while i < bytes.count && ((97...122).contains(bytes[i]) || (65...90).contains(bytes[i])) { i += 1 }
                guard i > start, i-start <= 32 else { return nil }
                let word = String(decoding:bytes[start..<i],as:UTF8.self)
                let numberStart = i
                if i < bytes.count && bytes[i] == 45 { i += 1 }
                while i < bytes.count && (48...57).contains(bytes[i]) { i += 1 }
                guard i-numberStart <= 9 else { return nil }
                let n = Int(String(decoding:bytes[numberStart..<i],as:UTF8.self))
                guard i == numberStart || n != nil else { return nil }
                if i < bytes.count && bytes[i] == 32 { i += 1 }
                switch word {
                case "rtf": guard start == 2, n == 1 else { return nil }
                case "ansicpg": guard n == 1252 else { return nil }
                case "fonttbl","colortbl","expandedcolortbl":
                    guard stack.count == 2, units.isEmpty else { return nil }
                    table = true
                case "uc":
                    guard let n, n == 0 || n == 1 else { return nil }
                    skip = n
                case "u":
                    guard let n, (-32768...65535).contains(n), n != 0 else { return nil }
                    if !table { units.append(UInt16(truncatingIfNeeded:n)) }
                    if skip == 1 {
                        guard i < bytes.count, bytes[i] == 63 else { return nil }
                        i += 1
                    }
                case "par","line","tab": if !table { units.append(word == "tab" ? 9 : 10) }
                default:
                    guard layout.contains(word) || (table && tableWords.contains(word)) else { return nil }
                }
            default:
                guard (32...126).contains(b) else { return nil }
                if !table { units.append(UInt16(b)) }
            }
        }
        guard stack.isEmpty, !units.isEmpty else { return nil }
        let text = String(decoding:units,as:UTF16.self)
        return text.utf16.elementsEqual(units) ? text : nil
    }
}
