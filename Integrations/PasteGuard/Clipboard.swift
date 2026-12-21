import AppKit
import CryptoKit
import UniformTypeIdentifiers

struct ClipboardSnapshot: Sendable {
    enum Failure: Error { case changed, incomplete, unsupported }
    struct Stamp: Equatable, Sendable {
        let version: Int
        let digest: Data
        let bytes: Int
        let canReplay: Bool
    }
    enum Source: String, Sendable {
        case plain = "Plain text", combined = "Combined text", html = "HTML", rtf = "RTF"
        case link = "Link", title = "Link title", attribute = "HTML link", formats = "Clipboard formats"
        case image = "Image", preview = "Link preview"
    }
    enum Delivery: Equatable, Sendable {
        case original, plain(Stamp), ask
    }
    struct Assessment: Sendable {
        let finding: Finding
        let source: Source
        let original: Bool
        // Only a stamp crosses the decision UI, never the clipboard text.
        var plainCopy: Stamp? = nil
        // Distinct from a clean copy. This only authorizes the explicitly
        // labelled one-time paste action after a credential warning.
        var sensitivePaste: Stamp? = nil
        // A finding confined to a discarded representation must never
        // authorize replay of the original or copying a flagged value.
        var textOnlyPaste: Stamp? = nil
        var formattingOnly = false

        func automaticDelivery(stripFormatting: Bool) -> Delivery {
            if original && finding.verdict == .allow { return .original }
            guard stripFormatting, formattingOnly, !original, finding.verdict == .review,
                  let plainCopy, plainCopy.canReplay else { return .ask }
            return .plain(plainCopy)
        }
    }
    private struct Candidate: Sendable {
        let text: String
        let source: Source
        var plain: String? = nil
    }
    private static let maximum = 1_048_576
    private static let plain = ["public.utf8-plain-text","public.utf16-plain-text","public.utf16-external-plain-text"]
    private static let rich = ["public.html","public.rtf","public.url","public.url-name"]
    // Binary raster formats only. SVG is XML text and PDF can carry text, so neither qualifies.
    private static let raster: Set<String> = [
        "public.png","public.tiff","public.jpeg","public.heic","public.heif",
        "com.compuserve.gif","org.webmproject.webp","com.microsoft.bmp","public.avif"
    ]
    private static func isRaster(_ key: String) -> Bool {
        if raster.contains(key) { return true }
        // Legacy AppKit names such as "Apple PNG pasteboard type" resolve to public.png.
        guard let type = UTType(tag:key,tagClass:UTTagClass(rawValue:"com.apple.nspboard-type"),conformingTo:nil)
        else { return false }
        return raster.contains(type.identifier)
    }
    // Safari adds a keyed archive with the page title, summary and icons beside a
    // copied link. Only its property list is read and no class is instantiated.
    private static let linkPreview = "com.apple.linkpresentation.metadata"
    // Universal Clipboard marks text from another device with an empty flag and
    // repeats the UTF-8 text as public.text.
    private static let remoteMarker = "com.apple.is-remote-clipboard"
    private static let genericText = "public.text"
    // WebKit and AppKit write these richer copies of a text selection. They are
    // never read and never replayed. Extracting the checked plain text discards them.
    private static let discardable: Set<String> = [
        "com.apple.webarchive","com.apple.WebKit.custom-pasteboard-data","com.apple.flat-rtfd"
    ]
    static let privateCategory = "Private clipboard content"
    private static let sourceURL = "org.chromium.source-url"
    private static let sourceFrame = "org.chromium.internal.source-rfh-token"

    // Validate the wire shape, never use these untrusted tags to identify the destination.
    private static func validFrame(_ data: Data?) -> Bool {
        guard let data, data.count == 24, data.starts(with:[20,0,0,0]) else { return false }
        let child = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset:4,as:Int32.self) }
        return Int32(littleEndian:child) > 0 && data.suffix(16).contains(where: { $0 != 0 })
    }

    private static func chatSource(_ url: String) -> Bool {
        let prefix = "https://claude.ai/chat/"
        guard url.utf8.count == prefix.utf8.count + 36, url.hasPrefix(prefix) else { return false }
        let id = String(url.dropFirst(prefix.count))
        return UUID(uuidString:id)?.uuidString.lowercased() == id.lowercased()
    }
    private static let smartPaste = UTType(tag:"NeXT smart paste pasteboard type",
        tagClass:UTTagClass(rawValue:"com.apple.nspboard-type"),conformingTo:.data)?.identifier
    let stamp: Stamp
    private let candidates: [Candidate]
    private let problem: String?
    private let plainCopyText: String?
    // Every item holds raster image data and nothing else. Image bytes are never
    // read, so there is no text to scan and the original may be replayed.
    private let imagesOnly: Bool
    // A rich copy was left unread. The original can never be replayed.
    private let formatsDropped: Bool
    // The source app marked the content as concealed, e.g. a password manager.
    private let concealed: Bool

    /// The pasteboard types whose bytes are fetched. Every other type is recorded
    /// by name only.
    static func reads(_ key: String) -> Bool {
        plain.contains(key) || rich.contains(key) || key == smartPaste || key == sourceURL ||
            key == sourceFrame || key == linkPreview || key == remoteMarker || key == genericText
    }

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
                // Never resolve files, attachments, promises or opaque providers.
                guard reads(key) else {
                    representations[key] = Data()
                    continue
                }
                guard let data = item.data(forType:type) else { throw Failure.incomplete }
                // A preview with a large image keeps the earlier review instead of failing the paste.
                if key == linkPreview && data.count > remaining {
                    representations[key] = Data()
                    continue
                }
                guard data.count <= remaining else { throw Failure.incomplete }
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
        var scans = [Candidate]()
        var size = 0
        var complete = !items.isEmpty && items.count <= 16
        var combined = [String]()
        var copy: String?
        var mayCopy = items.count == 1
        var dropped = false
        var marked = false
        let images = !items.isEmpty && items.count <= 16 && items.allSatisfy { item in
            (1...16).contains(item.count) && item.keys.contains(where:Self.isRaster)
                && item.keys.allSatisfy { Self.isRaster($0) || $0 == Self.remoteMarker && item[$0]?.isEmpty == true }
        }
        for item in items.prefix(16) {
            guard (1...16).contains(item.count) else { complete = false; continue }
            append(Data([UInt8(item.count)]))
            var plainValue: String?
            var rich = [String:String]()
            var origin: String?
            var preview: [String]?
            for key in item.keys.sorted() {
                let bytes = item[key]!
                guard bytes.count <= Self.maximum - size else { complete = false; mayCopy = false; continue }
                size += bytes.count
                append(Data(key.utf8)); append(bytes)
                if images || key == Self.sourceFrame { continue }
                if key == Self.sourceURL {
                    if bytes.count <= 8192, let value = String(data:bytes,encoding:.utf8) {
                        origin = value
                        scans.append(Candidate(text:value,source:.link))
                    }
                    continue
                }
                // Only an empty hint on the same item as actual text is metadata.
                // A missing payload must never be synthesized as an empty hint.
                if key == Self.smartPaste, bytes.isEmpty,
                   Self.plain.contains(where: { item[$0]?.isEmpty == false }) { continue }
                if key == Self.remoteMarker, bytes.isEmpty,
                   Self.plain.contains(where: { item[$0]?.isEmpty == false }) { continue }
                if key == Self.genericText, !bytes.isEmpty, item["public.utf8-plain-text"] == bytes { continue }
                if key == Self.linkPreview, let strings = Self.previewStrings(bytes) {
                    preview = strings
                    continue
                }
                if Self.discardable.contains(key) {
                    dropped = true
                    continue
                }
                guard Self.plain.contains(key) || Self.rich.contains(key) else {
                    issue = "Unsupported clipboard content"
                    complete = false
                    // Transient and generated markers ask clipboard history to skip an
                    // entry. Only a concealed or password marker declares private data.
                    let name = key.lowercased()
                    if name.contains("concealed") || name.contains("password") {
                        mayCopy = false
                        marked = true
                    }
                    continue
                }
                // Foundation can discard a final unpaired byte. Do not grant
                // either kind of replay for a truncated text alternative.
                if key.hasPrefix("public.utf16-") && !bytes.count.isMultiple(of:2) ||
                   key == "public.utf16-external-plain-text" && !bytes.starts(with:[0xff,0xfe]) && !bytes.starts(with:[0xfe,0xff]) ||
                   key == "public.utf16-plain-text" && bytes.starts(with:[0xfe,0xff]) {
                    complete = false
                    mayCopy = false
                    continue
                }
                let encoding: String.Encoding = switch key {
                case "public.utf16-external-plain-text": .utf16
                case "public.utf16-plain-text": .utf16LittleEndian
                default: .utf8
                }
                guard let text = String(data:bytes,encoding:encoding), !text.utf8.contains(0) else {
                    complete = false
                    mayCopy = false
                    continue
                }
                if Self.rich.contains(key) {
                    rich[key] = text
                } else if let plainValue, !plainValue.utf8.elementsEqual(text.utf8) {
                    // Every plain alternative is scanned. Extraction uses the UTF-8 one.
                    scans.append(Candidate(text:text,source:.plain))
                    issue = "Different clipboard representations"
                } else if plainValue == nil {
                    scans.append(Candidate(text:text,source:.plain))
                    plainValue = text
                }
            }
            if item[Self.sourceURL] != nil || item[Self.sourceFrame] != nil {
                if items.count != 1 || plainValue?.isEmpty != false || rich["public.html"]?.isEmpty != false ||
                   !Self.validFrame(item[Self.sourceFrame]) || origin.map(Self.chatSource) != true {
                    issue = "Unverified clipboard source"
                    complete = false
                }
            }
            if let url = rich["public.url"] {
                scans.append(Candidate(text:url,source:.link))
                if let plainValue, !plainValue.utf8.elementsEqual(url.utf8) {
                    issue = "Different clipboard representations"
                }
            }
            if let preview {
                for text in preview { scans.append(Candidate(text:text,source:.preview)) }
                if rich["public.url"] == nil { issue = "Unverified link preview"; complete = false }
            }
            if let title = rich["public.url-name"] {
                scans.append(Candidate(text:title,source:.title))
                if rich["public.url"] == nil { issue = "Unverified link title"; complete = false }
            }
            if let html = rich["public.html"] { scans.append(Candidate(text:html,source:.html,plain:plainValue)) }
            if let rtf = rich["public.rtf"] { scans.append(Candidate(text:rtf,source:.rtf,plain:plainValue)) }
            if let value = plainValue ?? rich["public.url"] { combined.append(value) }
            // Only bytes scanned above qualify: a skipped or undecodable alternative
            // already disabled extraction.
            if let bytes = item["public.utf8-plain-text"], !bytes.isEmpty, let text = String(data:bytes,encoding:.utf8) {
                copy = text
            }
        }
        if !images && (!complete || scans.isEmpty) { issue = issue ?? "Incomplete scan" }
        if combined.count > 1 {
            scans.append(Candidate(text:combined.joined(separator:"\n"),source:.combined))
            scans.append(Candidate(text:combined.joined(),source:.combined))
        }
        candidates = scans
        plainCopyText = mayCopy ? copy : nil
        problem = issue
        imagesOnly = images
        formatsDropped = dropped
        concealed = marked
        stamp = Stamp(version:version,digest:Data(hash.finalize()),bytes:size,
                      canReplay:complete && (images || !scans.isEmpty))
    }

    /// Returns every string in a keyed archive for scanning: title, summary, URLs and
    /// class names. Image data, numbers and references are skipped. No object is decoded.
    private static func previewStrings(_ data: Data) -> [String]? {
        guard !data.isEmpty,
              let root = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              root["$archiver"] as? String == "NSKeyedArchiver",
              let objects = root["$objects"] as? [Any], objects.count <= 4096 else { return nil }
        var strings = [String]()
        var pending: [Any] = [root]
        var visited = 0
        while let next = pending.popLast() {
            visited += 1
            guard visited <= 16384 else { return nil }
            switch next {
            case let text as String: if text != "$null" { strings.append(text) }
            case let list as [Any]: pending.append(contentsOf:list)
            case let map as [String:Any]: pending.append(contentsOf:map.values)
            default: break
            }
        }
        return strings
    }

    @MainActor func replaceWithPlain(on board: NSPasteboard, authorized: Stamp?) -> Stamp? {
        guard authorized == stamp, let plainCopyText, board.changeCount == stamp.version else { return nil }
        let generation = board.clearContents()
        guard generation != stamp.version, board.changeCount == generation, board.setString(plainCopyText,forType:.string),
              let fresh = try? Self.capture(board,version:generation),
              fresh.stamp == Self(version:generation,items:[["public.utf8-plain-text":Data(plainCopyText.utf8)]]).stamp
        else { return nil }
        return fresh.stamp
    }

    @MainActor func copyPlain(to board: NSPasteboard, authorized: Stamp?) -> Bool {
        replaceWithPlain(on:board,authorized:authorized) != nil
    }

    /// Collapses each whitespace run to one LF when it contains a line break, otherwise
    /// to one space, and trims the ends. Non-whitespace characters and their order are kept.
    static func layout(_ text: String) -> String {
        var result = ""
        var run: Character?
        for character in text {
            if character.isWhitespace {
                if character.isNewline { run = "\n" } else if run == nil { run = " " }
                continue
            }
            if let separator = run, !result.isEmpty { result.append(separator) }
            run = nil
            result.append(character)
        }
        return result
    }

    func inspect(vault: Protected, ai: Bool) async -> Assessment? {
        if imagesOnly && stamp.canReplay && problem == nil {
            return Assessment(finding:Finding(verdict:.allow,category:"Image",method:"No text to scan"),
                              source:.image,original:true)
        }
        if concealed {
            return Assessment(finding:Finding(verdict:.block,category:Self.privateCategory,method:"Source app marker"),
                              source:.formats,original:false)
        }
        var pending: (Finding,Source)?
        var issue = problem ?? (formatsDropped ? "Unverified rich formatting" : nil)
        var original = stamp.canReplay && !formatsDropped
        let canExtract = plainCopyText != nil
        var scans = [Candidate]()
        var blocked: (Finding,Source)?
        var plainChecked = false
        var plainNeedsDecision = false
        var unsupportedFormatting = formatsDropped
        // A known difference between representations. Extracting the checked plain
        // text stays possible, but never automatically.
        var conflict = false
        var invalidLink = false
        func record(_ finding: Finding, _ source: Source) {
            if source == .plain {
                plainChecked = true
                if finding.verdict != .allow { plainNeedsDecision = true }
            }
            switch finding.verdict {
            case .block: blocked = blocked ?? (finding,source)
            case .review: pending = pending ?? (finding,source)
            case .allow: break
            }
        }
        for item in candidates {
            guard !Task.isCancelled else { return nil }
            switch item.source {
            case .html:
                guard let parsed = SimpleHTML.parse(item.text) else {
                    scans.append(item)
                    issue = "Unverified HTML formatting"
                    unsupportedFormatting = true
                    original = false
                    continue
                }
                // The grammar consumes all markup. Preserve exact registered
                // matches across tags without classifying syntax as prose.
                switch vault.match(item.text) {
                case .block: record(Finding(verdict:.block,category:"Protected secret",method:"HMAC-SHA256"),.html)
                case .review: record(Finding(verdict:.review,category:"Protected secrets",method:"Scan limit"),.html)
                case .allow: break
                }
                for href in parsed.links { scans.append(Candidate(text:href,source:.attribute)) }
                let standard = item.plain?.utf8.elementsEqual(parsed.text.utf8) == true
                let compact = item.plain?.utf8.elementsEqual(parsed.compact.utf8) == true
                if !standard {
                    scans.append(Candidate(text:parsed.text,source:.html))
                }
                if !compact && !parsed.compact.utf8.elementsEqual(parsed.text.utf8) {
                    scans.append(Candidate(text:parsed.compact,source:.html))
                }
                // Serializers differ only in layout whitespace, e.g. Claude puts a
                // literal LF between list items. Both texts are scanned in full above;
                // this only decides whether the original formatting may be replayed.
                let plainLayout = item.plain.map(Self.layout)
                let sameLayout = plainLayout == Self.layout(parsed.text) || plainLayout == Self.layout(parsed.compact)
                if (!standard && !compact && !sameLayout) || !parsed.equivalent {
                    issue = "Different clipboard representations"
                    conflict = true
                }
            case .rtf:
                scans.append(item)
                guard let decoded = SimpleRTF.decode(item.text) else {
                    issue = "Unverified RTF formatting"
                    unsupportedFormatting = true
                    original = false
                    continue
                }
                if item.plain?.utf8.elementsEqual(decoded.utf8) != true {
                    scans.append(Candidate(text:decoded,source:.rtf))
                    issue = "Different clipboard representations"
                    conflict = true
                }
            default: scans.append(item)
            }
        }
        for item in scans {
            guard !Task.isCancelled else { return nil }
            let standalone = item.source == .link || item.source == .attribute
            let links = WebLinks.inspect(item.text,standalone:standalone)
            // Only a URL representation can be unverifiable. The plain text,
            // scanned on its own, may still be extracted.
            if links.invalid {
                invalidLink = true
                issue = "Unverified link"
                original = false
            }
            let linkSource: Source = item.source == .plain ? .plain : .link
            if links.userInfo {
                record(Finding(verdict:.block,category:"URL credentials",method:"Link inspection"),linkSource)
            }
            if links.sensitiveParameter {
                record(Finding(verdict:.review,category:"Possible URL credential",method:"Link inspection"),linkSource)
            }
            for decoded in links.decoded {
                guard !Task.isCancelled else { return nil }
                record(Scanner.scan(decoded,vault:vault),standalone ? item.source : linkSource)
            }
            record(Scanner.scan(item.text,vault:vault),item.source)
        }
        guard !Task.isCancelled else { return nil }
        // A warning on the plain text itself, including a scan limit, can only
        // be overridden by the explicit one-time sensitive action.
        let sensitive = !original && canExtract && plainNeedsDecision ? stamp : nil
        let textOnly = !original && canExtract && plainChecked && !plainNeedsDecision ? stamp : nil
        if let (finding,source) = blocked {
            return Assessment(finding:finding,source:source,original:original,sensitivePaste:sensitive,textOnlyPaste:textOnly)
        }
        if let (finding,source) = pending {
            let result = await Intelligence.refine(finding,enabled:ai)
            return Assessment(finding:result,source:source,original:original,sensitivePaste:sensitive,textOnlyPaste:textOnly)
        }
        if let issue {
            // Only a clean, single UTF-8 alternative can bypass a formatting prompt.
            // Initial capture issues, conflicts and scanner findings never qualify.
            let clean = unsupportedFormatting && problem == nil && !invalidLink && !conflict && canExtract && plainChecked && !plainNeedsDecision
            return Assessment(finding:Finding(verdict:.review,category:issue,method:"Clipboard inspection"),
                              source:.formats,original:original,plainCopy:!original && canExtract ? stamp : nil,
                              formattingOnly:clean)
        }
        return Assessment(finding:Finding(verdict:.allow,category:"Plain text",method:"Local scan"),
                          source:.plain,original:original)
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
