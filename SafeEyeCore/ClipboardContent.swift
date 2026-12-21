import Foundation

/// Only parse data. Never load a URL, render a document or expand a DTD.
enum WebLinks {
    private static let links = try! NSRegularExpression(pattern: #"(?i)https?://[^\s<>"']+"#)
    private static let parameter = try! NSRegularExpression(
        pattern: #"(?i)[?&#;](?:(?:api|access|auth|session|refresh|id|pushover)[_-]?)?(?:key|token|password|passwd|secret|authorization)=[^&#;\s]"#)
    // Browsers end the authority at the first slash, question mark or hash, and an @
    // before that point introduces user information. This needs no successful parse.
    // Like the link pattern, whitespace, quotes and angle brackets end the link.
    private static let authority = try! NSRegularExpression(pattern: #"(?i)https?://[^/?#\s<>"']*@"#)

    struct Inspection {
        var decoded = [String]()
        var invalid = false
        var userInfo = false
        var sensitiveParameter = false
    }

    /// Decodes every well-formed %XX escape and keeps anything else literally.
    /// Invalid UTF-8 becomes U+FFFD. A malformed escape hides no characters.
    static func lenientlyDecoded(_ raw: String) -> String {
        func hex(_ b: UInt8) -> UInt8? {
            switch b {
            case 48...57: b-48
            case 65...70: b-55
            case 97...102: b-87
            default: nil
            }
        }
        let units = Array(raw.utf8)
        var bytes = [UInt8]()
        bytes.reserveCapacity(units.count)
        var i = 0
        while i < units.count {
            if units[i] == 37, i+2 < units.count, let high = hex(units[i+1]), let low = hex(units[i+2]) {
                bytes.append(high << 4 | low)
                i += 3
            } else {
                bytes.append(units[i])
                i += 1
            }
        }
        return String(decoding:bytes,as:UTF8.self)
    }

    // A URL representation names one link, so its authority ends only at a slash,
    // question mark or hash. Text may quote a link, which ends it. A URL
    // representation also gets the text rule, which finds a later or indented link.
    private static let wholeAuthority = try! NSRegularExpression(pattern: #"\A(?i)https?://[^/?#]*@"#)
    private static let wholeScheme = try! NSRegularExpression(pattern: #"\A(?i)(?:https?://|mailto:|tel:)\S"#)

    /// Percent-decodes once, strictly when possible and otherwise leniently.
    private static func decode(_ raw: String) -> String {
        if let strict = raw.removingPercentEncoding,
           !strict.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) { return strict }
        return lenientlyDecoded(raw)
    }

    /// The caller also scans the original. Decode once, including fragments and
    /// separators, so escaped assignment names are visible to the same rules.
    /// A link a strict parser rejects, for example one with unencoded letters such
    /// as ł or a `|`, is decoded leniently and checked for user information by its
    /// authority. Text is never unverifiable: past 64 links or a link over 8192
    /// UTF-16 units, the whole text is decoded once and checked the same way.
    /// A URL representation is unverifiable when it is not one HTTP(S), mailto or
    /// tel link without whitespace. Its decoded value is still scanned.
    static func inspect(_ text: String, standalone: Bool) -> Inspection {
        var result = Inspection()
        func check(_ decoded: String, whole: Bool) {
            let range = NSRange(decoded.startIndex...,in:decoded)
            if parameter.firstMatch(in:decoded,range:range) != nil { result.sensitiveParameter = true }
            if authority.firstMatch(in:decoded,range:range) != nil
                || whole && wholeAuthority.firstMatch(in:decoded,range:range) != nil { result.userInfo = true }
        }
        if standalone {
            let source = text as NSString
            let range = NSRange(location:0,length:source.length)
            let decoded = decode(text)
            if !decoded.utf8.elementsEqual(text.utf8) { result.decoded.append(decoded) }
            check(text,whole:true)
            check(decoded,whole:true)
            if source.length > 8192 || wholeScheme.firstMatch(in:text,range:range) == nil
                || text.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0)
                    || CharacterSet.controlCharacters.contains($0) }) {
                result.invalid = true
                return result
            }
            if !text.contains("\\"), let url = URLComponents(string:text,encodingInvalidCharacters:false),
               url.user != nil || url.password != nil { result.userInfo = true }
            return result
        }
        guard text.contains("://") else { return result }
        let source = text as NSString
        let range = NSRange(location:0,length:source.length)
        if authority.firstMatch(in:text,range:range) != nil { result.userInfo = true }
        var count = 0, overflow = false
        links.enumerateMatches(in:text,range:range) { match, _, stop in
            guard let span = match?.range else { return }
            count += 1
            guard count <= 64, span.length <= 8192 else {
                overflow = true
                stop.pointee = true
                return
            }
            let raw = source.substring(with:span)
            let decoded = decode(raw)
            if !decoded.utf8.elementsEqual(raw.utf8) { result.decoded.append(decoded) }
            check(decoded,whole:false)
            if !raw.contains("\\"), let url = URLComponents(string:raw,encodingInvalidCharacters:false),
               let host = url.host, !host.isEmpty, url.user != nil || url.password != nil { result.userInfo = true }
        }
        if overflow {
            let decoded = lenientlyDecoded(text)
            if !decoded.utf8.elementsEqual(text.utf8) { result.decoded.append(decoded) }
            check(decoded,whole:false)
        }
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
    // Only preserve inert typography with bounded, closed value grammars.
    // No CSS evaluation, resource references, escapes or arbitrary identifiers.
    private static let color = try! NSRegularExpression(
        pattern: #"\A(?:#(?:[0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})|(?:rgb|rgba)\( *[0-9]{1,3} *, *[0-9]{1,3} *, *[0-9]{1,3}(?: *, *(?:0|1|0?\.[0-9]{1,4}))? *\)|black|white|transparent|inherit|currentcolor)\z"#)
    private static let size = try! NSRegularExpression(pattern:#"\A[0-9]{1,3}(?:\.[0-9]{1,3})?(?:px|pt|em|rem|%)\z"#)

    private static func typography(_ value: Substring) -> Bool {
        let declarations = value.split(separator:";")
        guard (1...24).contains(declarations.count) else { return false }
        for declaration in declarations {
            let parts = declaration.split(separator:":",maxSplits:1)
            guard parts.count == 2 else { return false }
            let name = parts[0].trimmingCharacters(in:.whitespaces).lowercased()
            let argument = parts[1].trimmingCharacters(in:.whitespaces).lowercased()
            let range = NSRange(argument.startIndex...,in:argument)
            let accepted = switch name {
            case "color","background-color": color.firstMatch(in:argument,range:range) != nil
            case "font-size": size.firstMatch(in:argument,range:range) != nil
            case "font-style": ["normal","italic","oblique"].contains(argument)
            case "font-weight": ["normal","bold","100","200","300","400","500","600","700","800","900"].contains(argument)
            case "white-space": ["normal","pre","pre-wrap","pre-line","break-spaces","nowrap"].contains(argument)
            default: false
            }
            if !accepted { return false }
        }
        return true
    }

    private static func presentationTag(_ raw: String) -> String? {
        guard raw.utf8.count <= 2048, let space = raw.firstIndex(of:" ") else { return nil }
        let name = String(raw[..<space])
        guard blocks.contains(name) || inline.contains(name) else { return nil }
        var attributes = raw[space...]
        var seen = Set<String>()
        while !attributes.isEmpty {
            guard attributes.first == " ", let eq = attributes.firstIndex(of:"=") else { return nil }
            let key = String(attributes[..<eq].dropFirst())
            let rest = attributes[eq...].dropFirst()
            guard seen.insert(key).inserted, let quote = rest.first, quote == "\"" || quote == "'",
                  let end = rest.dropFirst().firstIndex(of:quote) else { return nil }
            let value = rest[..<end].dropFirst()
            switch key {
            case "dir" where ["ltr","rtl","auto"].contains(String(value)): break
            case "style" where typography(value): break
            default: return nil
            }
            attributes = rest[end...].dropFirst()
        }
        return name
    }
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
            let tag = presentationTag(rawTag) ?? rawTag
            i = end+1
            if tag.hasPrefix("/") {
                let name = String(tag.dropFirst())
                guard stack.popLast() == name else { return nil }
                if name == "a", let start = anchorStart, let href = result.links.last {
                    // An e-mail address labels its own mailto link.
                    let label = Array(result.text.utf8.dropFirst(start))
                    if !label.elementsEqual(href.utf8) && !(Array("mailto:".utf8) + label).elementsEqual(href.utf8) {
                        result.equivalent = false
                    }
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
            } else if ["word","keyword","operator","punctuation","comment","string","number","identifier"]
                .contains(where: { tag == "span data-token=\"\($0)\"" }) {
                stack.append("span")
            } else if tag.hasPrefix("a href="), tag.utf8.count > 9,
                      let quote = tag.utf8.dropFirst(7).first, quote == 34 || quote == 39,
                      tag.utf8.last == quote,
                      anchorStart == nil, result.links.count < 64 {
                let attr = Array(tag.utf8.dropFirst(8).dropLast())
                guard !attr.contains(quote), !attr.contains(60), let href = unescape(attr[...]) else { return nil }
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
