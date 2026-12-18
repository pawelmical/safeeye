import Foundation

/// Only parse data. Never load a URL, render a document or expand a DTD.
enum WebLinks {
    private static let links = try! NSRegularExpression(pattern: #"(?i)https?://[^\s<>"']+"#)
    private static let parameter = try! NSRegularExpression(
        pattern: #"(?i)[?&#;](?:(?:api|access|auth|session|refresh|id|pushover)[_-]?)?(?:key|token|password|passwd|secret|authorization)=[^&#;\s]"#)

    struct Inspection {
        var decoded = [String]()
        var invalid = false
        var userInfo = false
        var sensitiveParameter = false
    }

    /// The caller also scans the original. Decode once, including fragments and
    /// separators, so escaped assignment names are visible to the same rules.
    static func inspect(_ text: String, standalone: Bool) -> Inspection {
        var result = Inspection()
        guard standalone || text.contains("://") else { return result }
        let source = text as NSString
        let range = NSRange(location:0,length:source.length)
        var count = 0
        links.enumerateMatches(in:text,range:range) { match, _, stop in
            guard let span = match?.range else { return }
            count += 1
            guard count <= 64, span.length <= 8192 else {
                result.invalid = true
                stop.pointee = true
                return
            }
            if standalone && span != range { result.invalid = true }
            let raw = source.substring(with:span)
            guard let decoded = raw.removingPercentEncoding,
                  !decoded.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
                result.invalid = true
                return
            }
            if !decoded.utf8.elementsEqual(raw.utf8) { result.decoded.append(decoded) }
            if parameter.firstMatch(in:decoded,range:NSRange(decoded.startIndex...,in:decoded)) != nil {
                result.sensitiveParameter = true
            }
            guard !raw.contains("\\"), let url = URLComponents(string:raw,encodingInvalidCharacters:false),
                  let host = url.host, !host.isEmpty else { result.invalid = true; return }
            if url.user != nil || url.password != nil { result.userInfo = true }
        }
        if standalone && count != 1 { result.invalid = true }
        return result
    }
}

/// A deliberately small grammar for fragments paired with a plain alternative.
/// Every accepted attribute is either fixed syntax or a separately scanned URL.
struct SimpleHTML {
    var text = ""
    // Some selection serializers omit separators between adjacent list items.
    // Never strip literal whitespace or explicit line breaks.
    var compact = ""
    var links = [String]()
    var equivalent = true
    private static let inline: Set<String> = ["span","code","strong","em","b","i","u","s","kbd","small"]
    private static let blocks: Set<String> = ["p","div","pre","blockquote","li","ul","ol"]
    private static let directed: [String:String] = {
        var result = [String:String]()
        for name in blocks.union(inline) {
            for direction in ["ltr","rtl","auto"] {
                result["\(name) dir=\"\(direction)\""] = name
            }
        }
        return result
    }()
    private static let entities = ["amp":"&","lt":"<","gt":">","quot":"\"","apos":"'","nbsp":"\u{a0}"]

    private static func unescape(_ bytes: ArraySlice<UInt8>) -> String? {
        var result = [UInt8]()
        var i = bytes.startIndex
        while i < bytes.endIndex {
            guard bytes[i] == 38 else { result.append(bytes[i]); i += 1; continue }
            guard let end = bytes[(i+1)...].prefix(12).firstIndex(of:59) else { return nil }
            let name = String(decoding:bytes[(i+1)..<end],as:UTF8.self)
            if let literal = entities[name] {
                result.append(contentsOf:literal.utf8)
            } else {
                let hex = name.hasPrefix("#x") || name.hasPrefix("#X")
                guard name.hasPrefix("#"), let n = UInt32(name.dropFirst(hex ? 2 : 1),radix:hex ? 16 : 10),
                      n >= 32, !(127...159).contains(n), let scalar = UnicodeScalar(n) else { return nil }
                result.append(contentsOf:String(scalar).utf8)
            }
            i = end+1
        }
        return String(bytes:result,encoding:.utf8)
    }

    static func parse(_ raw: String) -> Self? {
        guard raw.utf8.count <= 131072 else { return nil }
        // Some clipboard producers wrap a fragment in a UTF-8 declaration
        // and two fixed boundary comments. No other comments are discarded.
        var fragment = raw[...]
        for prefix in ["<meta charset=\"utf-8\">", "<meta charset='utf-8'>", "<meta charset=utf-8>"] {
            if fragment.prefix(prefix.count).lowercased() == prefix {
                fragment = fragment.dropFirst(prefix.count)
                break
            }
        }
        let start = "<!--StartFragment-->", stop = "<!--EndFragment-->"
        if fragment.hasPrefix(start), fragment.hasSuffix(stop) {
            fragment = fragment.dropFirst(start.count).dropLast(stop.count)
        }
        let bytes = Array(fragment.utf8)
        var stack = [String]()
        var result = Self()
        var i = 0, tags = 0
        var lineBreak = false
        var previousClose: String?
        var adjacentItems = false
        func flushBreak() {
            if lineBreak && !result.text.isEmpty {
                result.text += "\n"
                if !adjacentItems { result.compact += "\n" }
            }
            lineBreak = false
            adjacentItems = false
            previousClose = nil
        }
        var anchorStart: Int?
        while i < bytes.count {
            guard bytes[i] == 60 else {
                let end = bytes[i...].firstIndex(of:60) ?? bytes.count
                guard let text = unescape(bytes[i..<end]) else { return nil }
                // Chromium can put a literal LF between paragraph tags.
                if previousClose == "p" && text == "\n" { lineBreak = false }
                flushBreak()
                result.text += text
                result.compact += text
                i = end
                continue
            }
            tags += 1
            guard tags <= 2048, let end = bytes[(i+1)...].prefix(8192).firstIndex(of:62) else { return nil }
            let rawTag = String(decoding:bytes[(i+1)..<end],as:UTF8.self)
            let tag = directed[rawTag] ?? rawTag
            i = end+1
            if tag.hasPrefix("/") {
                let name = String(tag.dropFirst())
                guard stack.popLast() == name else { return nil }
                if name == "a", let start = anchorStart, let href = result.links.last {
                    if !result.text.utf8.dropFirst(start).elementsEqual(href.utf8) { result.equivalent = false }
                    anchorStart = nil
                }
                if blocks.contains(name) {
                    lineBreak = true
                    previousClose = name
                    adjacentItems = false
                }
                continue
            }
            if ["br","br/","br /"].contains(tag) {
                lineBreak = false
                flushBreak()
                result.text += "\n"
                result.compact += "\n"
                continue
            }
            guard stack.count < 24 else { return nil }
            if inline.contains(tag) || blocks.contains(tag) {
                if blocks.contains(tag) {
                    adjacentItems = previousClose == "li" && tag == "li" && (stack.last == "ol" || stack.last == "ul")
                    previousClose = nil
                    lineBreak = true
                }
                stack.append(tag)
            } else if tag == #"span style="white-space: pre-wrap;""# ||
                      tag == #"span style="white-space: pre;""# {
                stack.append("span")
            } else if ["word","keyword","operator","punctuation","comment","string","number","identifier"]
                .contains(where: { tag == "span data-token=\"\($0)\"" }) {
                stack.append("span")
            } else if tag.hasPrefix("a href=\""), tag.hasSuffix("\""), tag.utf8.count > 9,
                      anchorStart == nil, result.links.count < 64 {
                let attr = Array(tag.utf8.dropFirst(8).dropLast())
                guard !attr.contains(34), !attr.contains(60), let href = unescape(attr[...]) else { return nil }
                flushBreak()
                anchorStart = result.text.utf8.count
                result.links.append(href)
                stack.append("a")
            } else { return nil }
        }
        guard stack.isEmpty, tags > 0 else { return nil }
        return result
    }
}
