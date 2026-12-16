import Foundation

enum Verdict: Sendable { case allow, review, block }

struct Finding: Sendable {
    let verdict: Verdict
    let category: String
    let method: String
    // Only fixed scanner vocabulary can reach the model.
    var context: Context? = nil
    enum Context: String, Sendable {
        case configuration, authentication, deployment, documentation, identifier
    }
}

enum Scanner {
    private enum Kind {
        /// Any match blocks.
        case literal
        /// Blocks unless the assigned value is a recognised non-literal (see `harmless`).
        case assignment
        /// Blocks unless the bearer value is a placeholder or a short prose word.
        case bearer
        /// Blocks only when the input also mentions Pushover.
        case pushoverContext
    }

    private static func compile(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }

    // Order defines the reported category when several rules would block.
    // Assignment rules capture the key, separator and opening quote by name.
    private static let rules: [(String, Kind, NSRegularExpression)] = ([
        ("Private key", .literal, #"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----"#),
        ("GitHub", .literal, #"(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})"#),
        ("Anthropic", .literal, #"(?<![A-Za-z0-9])sk-ant-[A-Za-z0-9_-]{20,}"#),
        ("OpenAI", .literal, #"(?<![A-Za-z0-9])sk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{20,}"#),
        ("AWS", .literal, #"(?:AKIA|ASIA)[A-Z0-9]{16}"#),
        ("Stripe", .literal, #"(?:sk|rk)_(?:live|test)_[a-zA-Z0-9]{16,}"#),
        ("JWT", .literal, #"eyJ[\w-]{5,}\.[\w-]{4,}\.[\w-]{4,}"#),
        ("Bearer", .bearer, #"(?i)\bbearer[ \t]+(?<value>[a-z0-9._~+/=-]{6,})"#),
        ("Pushover", .literal, #"(?i)\b(?:pushover[_ -]?(?:api[_ -]?)?(?:token|user[_ -]?key|key)|user_key)["']?\s*[:=]\s*["']?[a-z0-9]{30}\b"#),
        ("Pushover", .pushoverContext, #"(?i)\b(?:token|user)["']?\s*[:=]\s*["']?[a-z0-9]{30}\b"#),
        ("Cloudflare", .assignment, #"(?i)\b(?<key>(?:cf|cloudflare)[_ -]?(?:api[_ -]?)?(?:key|token))["']?\s*(?<sep>[:=])\s*(?<q>["']?)[^\s"',}]{8,}"#),
        ("Configuration credential", .assignment, #"(?i)(?:\b|_)(?<key>api[_ -]?(?:key|token)|access[_ -]?token|password|passwd|secret(?:_access_key)?|authorization|pushover_token|user_key|session_token|token)["']?\s*(?<sep>[:=])\s*(?<q>["']?)[^\s"',}]{3,}"#)
    ] as [(String, Kind, String)]).map { ($0.0, $0.1, compile($0.2)) }

    // A bare `user` parameter with a Pushover-shaped value and no Pushover context.
    private static let pushoverUser = compile(#"(?i)\buser["']?\s*[:=]\s*["']?[a-z0-9]{30}\b"#)

    private static let candidate = compile(#"[A-Za-z0-9_+/=-]{20,256}"#)
    private static let keyPrefix = compile(#"^[A-Za-z_][A-Za-z0-9_-]*=(?!=)"#)
    // Hints are whole words or camelCase parts, so "keyboard", "author" and "tokenizer" do not count.
    private static let hint = compile(#"(?:(?<![A-Za-z])(?i:credentials?|o?auth(?:orization|entication)?|secrets?|tokens?|passwords?|passwd|pwd|api[_ -]?keys?|keys?|pushover|cloudflare|login)|(?<=[a-z])(?:Credentials?|Auth|Secrets?|Tokens?|Passwords?|Keys?|Login))(?![a-z])"#)
    // Hex and UUID values need one of these words, because "auth", "key" and
    // "login" commonly precede request IDs, primary keys and hashes.
    private static let strongHint = compile(#"(?:(?<![A-Za-z])(?i:credentials?|authorization|secrets?|tokens?|passwords?|passwd|pwd|(?:api|access|private)[_ -]?keys?)|(?<=[a-z])(?:Credentials?|Secrets?|Tokens?|Passwords?))(?![a-z])"#)

    // Value grammars. All are anchored and applied to at most `expressionLimit` UTF-16 units.
    private static let expressionLimit = 512
    private static let placeholder = compile(#"^(?:<[A-Za-z][A-Za-z _.-]{0,48}>|\$\{[A-Za-z_][A-Za-z0-9_]*\}|\$[A-Z_][A-Z0-9_]*|\$?\{\{\s*\.?[A-Za-z_][A-Za-z_.]*\s*\}\}|(?i:your)[_-][A-Za-z_-]{1,48}|(?i:(?:replace|change)[_-]?me)|(?i:replace[_-]with)[_-][A-Za-z_-]{1,48}|x{3,16}|X{3,16}|\*{3,16}|\.{3}|(?i:example|placeholder|redacted)|\[REDACTED\])$"#)
    private static let nullish = compile(#"^(?:nil|null|NULL|Null|None|undefined|nullptr|true|false|True|False)$"#)
    private static let typeName = compile(#"^(?:String|Substring|Data|SecureString|SecretString|SecretStr|NSString|string|str|bytes|Bytes|char\[\]|CharArray|&(?:'static\s+)?str|Option<(?:String|&str)>|Optional\[(?:str|bytes|SecretStr)\]|Optional<String>|(?:str|bytes)\s*\|\s*None)[?!]?"#)
    private static let environment = compile(#"^(?:await\s+)?(?:process\.env\.[A-Za-z_][A-Za-z0-9_]*|process\.env\[(?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\]|import\.meta\.env\.[A-Za-z_][A-Za-z0-9_]*|(?:os\.)?(?:getenv|Getenv)\((?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\)|os\.environ(?:\.get\((?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\)|\[(?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\])|ENV(?:\.fetch\((?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\)|\[(?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\])|\$_ENV\[(?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\]|System\.getenv\((?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\)|Environment\.GetEnvironmentVariable\((?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\)|(?:std::)?env::var\((?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\)(?:\?|\.ok\(\)|\.unwrap\(\))*|Deno\.env\.get\((?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\)|ProcessInfo\.processInfo\.environment\[(?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')\])(?:!|\s*(?:\?\?|\|\|)\s*(?:""|''|nil|null|undefined))?$"#)
    // Identifier chains, `::` paths and calls whose arguments are identifiers only.
    private static let reference = compile(#"^(?:(?:await|try[?!]?|new)\s+)*[A-Za-z_$][A-Za-z0-9_$]*(?:[?!]?\.[A-Za-z_$][A-Za-z0-9_$]*|::[A-Za-z_][A-Za-z0-9_]*|\((?:\s*(?:[A-Za-z_][A-Za-z0-9_]*\s*:\s*)?[A-Za-z_$][A-Za-z0-9_$.]*\s*(?:,\s*(?:[A-Za-z_][A-Za-z0-9_]*\s*:\s*)?[A-Za-z_$][A-Za-z0-9_$.]*\s*)*)?\))*[?!]?$"#)
    private static let declaration = compile(#"(?:^|[^A-Za-z0-9_])(?:let|var|const|val|final|auto|private|public|protected|internal|static|readonly|String|string|str|def|fn|func)(?:[^A-Za-z0-9_]|$)"#)
    // `self.password = …` and similar. `db.password = …` in a properties file is not a member target.
    private static let memberTarget = compile(#"(?:^|[^A-Za-z0-9_$])(?:self|this|cls|that)\._?$"#)
    private static let scheme = compile(#"^(?i:bearer|basic|token|digest)(?:\s+(.*))?$"#)
    private static let codeRoots: Set<String> = ["self", "this", "cls", "os", "env", "process", "config", "conf",
        "cfg", "settings", "options", "opts", "args", "params", "props", "ctx", "context", "app",
        "secrets", "credentials", "creds", "await", "try", "new"]
    private static let proseWord = compile(#"^(?:[a-z]{1,15}|[A-Z][a-z]{1,14})$"#)

    static func entropy(_ text: String) -> Double {
        var counts = [UInt8: Int]()
        for byte in text.utf8 { counts[byte, default: 0] += 1 }
        let n = Double(text.utf8.count)
        return counts.values.reduce(0) { result, count in
            let p = Double(count) / n
            return result - p * log2(p)
        }
    }

    static func scan(_ text: String, vault: Protected) -> Finding {
        guard text.utf8.count <= 1_048_576 else {
            return Finding(verdict: .review, category: "Large paste", method: "Size limit")
        }
        switch vault.match(text) {
        case .block: return Finding(verdict: .block, category: "Protected secret", method: "HMAC-SHA256")
        case .review: return Finding(verdict: .review, category: "Protected secrets", method: "Scan limit")
        case .allow: break
        }
        let source = text as NSString
        let range = NSRange(location: 0, length: source.length)
        let mentionsPushover = source.range(of: "pushover", options: .caseInsensitive).location != NSNotFound
        // Every rule is evaluated against every match until one blocks.
        // A harmless match never ends the scan and never hides another match.
        for (name, kind, regex) in rules {
            let hit: Bool
            switch kind {
            case .literal: hit = regex.firstMatch(in: text, range: range) != nil
            case .pushoverContext: hit = mentionsPushover && regex.firstMatch(in: text, range: range) != nil
            case .assignment, .bearer:
                var found = false
                regex.enumerateMatches(in: text, range: range) { match, _, stop in
                    guard let match else { return }
                    let safe = kind == .bearer ? harmlessBearer(match, source) : harmlessAssignment(match, source)
                    if !safe { found = true; stop.pointee = true }
                }
                hit = found
            }
            if hit { return Finding(verdict: .block, category: name, method: "Credential pattern") }
        }
        // No block. Ambiguous evidence below can only raise the verdict to review.
        // No context is attached, so this deterministic review never reaches the model.
        if pushoverUser.firstMatch(in: text, range: range) != nil {
            return Finding(verdict: .review, category: "Possible Pushover user key", method: "Credential pattern")
        }
        var result: Finding?
        candidate.enumerateMatches(in: text, range: range) { match, _, stop in
            guard var span = match?.range else { return }
            var value = source.substring(with: span)
            // `name=value` arrives as one candidate. Judge a long enough value on its own,
            // so the name joins the context instead of the value's alphabet.
            if let head = keyPrefix.firstMatch(in: value, range: NSRange(location: 0, length: span.length)),
               span.length - head.range.length >= 20 {
                span = NSRange(location: span.location + head.range.length, length: span.length - head.range.length)
                value = source.substring(with: span)
            }
            guard !identifierLike(value), !value.hasPrefix("sha1-"), !value.hasPrefix("sha256-"),
                  !value.hasPrefix("sha384-"), !value.hasPrefix("sha512-") else { return }
            // Hex and UUID strings are usually IDs, hashes or traces. They need a
            // strong credential word immediately before them.
            let hexLike = value.utf8.allSatisfy { isHex($0) || $0 == 45 }
            let reach = hexLike ? 32 : 80
            let start = max(0, span.location - reach)
            let window = NSRange(location: start, length: span.location - start)
            guard (hexLike ? strongHint : hint).firstMatch(in: text, range: window) != nil,
                  entropy(value) >= 3.5 else { return }
            let prefix = source.substring(with: NSRange(location: max(0, span.location - 80), length: span.location - max(0, span.location - 80))).lowercased()
            let context: Finding.Context = prefix.contains("example") ? .documentation :
                prefix.contains("deploy") ? .deployment : prefix.contains("auth") ? .authentication :
                prefix.contains("config") ? .configuration : .identifier
            result = Finding(verdict: .review, category: "Possible credential", method: "Context and entropy", context: context)
            stop.pointee = true
        }
        return result ?? Finding(verdict: .allow, category: "Plain text", method: "Local scan")
    }

    // MARK: Value classification

    private static func isHex(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...70).contains(byte) || (97...102).contains(byte)
    }

    /// Letters with `_`, `-` or `.` only: code identifiers rather than random tokens.
    private static func identifierLike(_ value: String) -> Bool {
        value.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45 || $0 == 46 }
    }

    private static func full(_ regex: NSRegularExpression, _ value: String) -> Bool {
        regex.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) != nil
    }

    private static func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The expression starting at `start`, ending at a newline, a top-level `;` or `,`,
    /// an unbalanced closing bracket, an unmatched quote or a line comment.
    /// Returns nil when it exceeds the inspection limit, so the caller blocks.
    private static func expression(_ s: NSString, from start: Int) -> String? {
        let limit = min(s.length, start + expressionLimit)
        var depth = 0, quote: unichar = 0, quoteStart = 0, i = start
        while i < limit {
            let c = s.character(at: i)
            if quote != 0 {
                if c == 92 { i += 2; continue }                      // backslash escape
                if c == quote { quote = 0 }
                else if c == 10 || c == 13 { i = quoteStart; break } // unmatched quote ends the expression
                i += 1
                continue
            }
            var stop = false
            switch c {
            case 10, 13: stop = true
            case 34, 39, 96: quote = c; quoteStart = i
            case 40, 91, 123: depth += 1
            case 41, 93, 125: if depth == 0 { stop = true } else { depth -= 1 }
            case 59, 44: stop = depth == 0
            case 47: stop = depth == 0 && i + 1 < s.length && s.character(at: i + 1) == 47
            case 35: stop = depth == 0 && i > start && [32, 9].contains(s.character(at: i - 1))
            default: break
            }
            if stop { break }
            i += 1
        }
        if quote != 0 { i = quoteStart }                             // quote still open at the end
        if i >= limit && limit < s.length { return nil }
        return trimmed(s.substring(with: NSRange(location: start, length: min(i, s.length) - start)))
    }

    private static func lineStart(_ s: NSString, before index: Int) -> Int {
        var i = index
        while i > 0, i > index - 256 {
            let c = s.character(at: i - 1)
            if c == 10 || c == 13 { break }
            i -= 1
        }
        return i
    }

    private static func harmlessBearer(_ match: NSTextCheckingResult, _ s: NSString) -> Bool {
        let start = match.range(withName: "value").location
        var end = start
        while end < s.length, end - start < 64,
              let scalar = UnicodeScalar(s.character(at: end)), !CharacterSet.whitespacesAndNewlines.contains(scalar) { end += 1 }
        let value = s.substring(with: NSRange(location: start, length: end - start))
        return full(placeholder, value) || full(proseWord, value)
    }

    private static func harmlessAssignment(_ match: NSTextCheckingResult, _ s: NSString) -> Bool {
        let keyRange = match.range(withName: "key"), sepRange = match.range(withName: "sep")
        let valueStart = match.range(withName: "q").location
        guard let value = expression(s, from: valueStart), !value.isEmpty else { return false }
        let key = s.substring(with: keyRange)
        let colon = s.character(at: sepRange.location) == 58
        let spaced = [32, 9].contains(s.character(at: max(0, sepRange.location - 1)))
            || (sepRange.location + 1 < s.length && [32, 9].contains(s.character(at: sepRange.location + 1)))
        let lineHead = lineStart(s, before: keyRange.location)
        let head = s.substring(with: NSRange(location: lineHead, length: keyRange.location - lineHead))
        let member = full(memberTarget, head)
        let declared = full(declaration, head)
        return harmless(value, key: key, colon: colon, spaced: spaced, member: member, declared: declared)
    }

    /// True only for values that cannot themselves be a credential literal:
    /// placeholders, null literals, type annotations, environment lookups and
    /// identifier references in code. Anything unrecognised is treated as a literal.
    private static func harmless(_ value: String, key: String, colon: Bool, spaced: Bool,
                                 member: Bool, declared: Bool) -> Bool {
        let ns = value as NSString
        if let first = value.utf8.first, [34, 39, 96].contains(first) {
            // A quoted value is a literal. Only a whole placeholder inside the quotes is harmless.
            guard ns.length >= 2, ns.character(at: ns.length - 1) == ns.character(at: 0) else { return false }
            let inner = ns.substring(with: NSRange(location: 1, length: ns.length - 2))
            return harmlessLiteral(inner, key: key)
        }
        if harmlessLiteral(value, key: key) || full(nullish, value) || full(environment, value) { return true }
        if colon, let type = typeName.firstMatch(in: value, range: NSRange(location: 0, length: ns.length)) {
            let rest = trimmed(ns.substring(from: type.range.length))
            if rest.isEmpty { return true }
            guard rest.hasPrefix("="), !rest.hasPrefix("==") else { return false }
            let continuation = trimmed(String(rest.dropFirst()))
            return harmless(continuation, key: key, colon: false, spaced: true, member: member, declared: true)
        }
        guard !colon, spaced || member || declared else { return false }
        if value.caseInsensitiveCompare(key) == .orderedSame { return member || declared }
        guard full(reference, value) else { return false }
        // A call cannot be an unquoted configuration value.
        if value.contains("(") { return true }
        guard value.contains(".") || value.contains("::") else { return false }
        // `password = Correct.Horse` in INI or properties files is a literal. Without a
        // declaration or member target, accept only common code roots.
        let root = value.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }.lowercased()
        return member || declared || codeRoots.contains(root)
    }

    /// Placeholder text, with an optional leading authorization scheme for header keys.
    private static func harmlessLiteral(_ value: String, key: String) -> Bool {
        if key.lowercased() == "authorization",
           let match = scheme.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) {
            let token = match.range(at: 1)
            guard token.location != NSNotFound else { return true }
            return full(placeholder, trimmed((value as NSString).substring(with: token)))
        }
        return full(placeholder, value)
    }
}
