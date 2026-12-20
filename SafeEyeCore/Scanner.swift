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
        /// A distinctive provider prefix joined to preceding letters. Blocks when the
        /// value mixes upper case, lower case and digits, as generated keys do.
        case embedded
        /// Classified by `Assignment.classify`.
        case assignment
        /// Classified by `Assignment.bearer`.
        case bearer
        /// Blocks only when the input also mentions Pushover.
        case pushoverContext
    }

    private static func compile(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }

    // Generic `sk-` must not follow a letter ("disk-", "task-"). A digit or a
    // percent-encoded separator such as %20 or %3D may precede it.
    private static let skBoundary = #"(?:(?<![A-Za-z])|(?<=%[0-9A-Fa-f]{2}))"#

    // Order defines the reported category when several rules would block.
    // Assignment rules capture the key, separator and opening quote by name.
    private static let rules: [(String, Kind, NSRegularExpression)] = ([
        ("Private key", .literal, #"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----"#),
        ("GitHub", .literal, #"(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})"#),
        ("Anthropic", .literal, skBoundary + #"sk-ant-[A-Za-z0-9_-]{20,}"#),
        ("Anthropic", .embedded, #"(?<=[A-Za-z])sk-ant-(?<value>[A-Za-z0-9_-]{20,})"#),
        ("OpenAI", .literal, skBoundary + #"sk-(?:proj-|svcacct-|admin-)?[A-Za-z0-9_-]{20,}"#),
        ("OpenAI", .embedded, #"(?<=[A-Za-z])sk-(?:proj|svcacct|admin)-(?<value>[A-Za-z0-9_-]{20,})"#),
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
    // Hex, UUID and letter-only values need one of these words close by, because
    // "auth", "key" and "login" commonly precede request IDs, hashes and identifiers.
    private static let strongHint = compile(#"(?:(?<![A-Za-z])(?i:credentials?|authorization|secrets?|tokens?|passwords?|passwd|pwd|(?:api|access|private)[_ -]?keys?)|(?<=[a-z])(?:Credentials?|Secrets?|Tokens?|Passwords?))(?![a-z])"#)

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
        // Every rule is evaluated against every match until one blocks. Harmless and
        // ambiguous matches never end the scan and never hide another match.
        var ambiguous: String?
        for (name, kind, regex) in rules {
            var hit = false
            switch kind {
            case .literal: hit = regex.firstMatch(in: text, range: range) != nil
            case .pushoverContext: hit = mentionsPushover && regex.firstMatch(in: text, range: range) != nil
            case .embedded:
                regex.enumerateMatches(in: text, range: range) { match, _, stop in
                    guard let match, generated(source.substring(with: match.range(withName: "value"))) else { return }
                    hit = true
                    stop.pointee = true
                }
            case .assignment, .bearer:
                regex.enumerateMatches(in: text, range: range) { match, _, stop in
                    guard let match else { return }
                    switch kind == .bearer ? Assignment.bearer(match, in: source) : Assignment.classify(match, in: source) {
                    case .literal: hit = true; stop.pointee = true
                    case .ambiguous: ambiguous = ambiguous ?? name
                    case .harmless: break
                    }
                }
            }
            if hit { return Finding(verdict: .block, category: name, method: "Credential pattern") }
        }
        // No block. Ambiguous evidence below can only raise the verdict to review.
        // No context is attached, so these deterministic reviews never reach the model.
        if let ambiguous {
            return Finding(verdict: .review, category: ambiguous, method: "Ambiguous value")
        }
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
            guard !value.hasPrefix("sha1-"), !value.hasPrefix("sha256-"),
                  !value.hasPrefix("sha384-"), !value.hasPrefix("sha512-") else { return }
            // A path of names such as `/run/secrets/db_password` or `//Private/OpenAI/credential`.
            let segments = value.split(separator: "/")
            if value.contains("/"), segments.count >= 2, value.utf8.count <= 128,
               segments.allSatisfy({ !generated(String($0)) && CodeExpression.nameLike(String($0)) }) { return }
            let letters = value.utf8.allSatisfy { isLetter($0) || $0 == 95 || $0 == 45 }
            // Letter-only values are code identifiers unless their case changes like random text.
            if letters && !randomCase(value) { return }
            // Hex, UUID and letter-only strings need a strong credential word immediately before them.
            let strict = letters || value.utf8.allSatisfy { isHex($0) || $0 == 45 }
            let reach = strict ? 32 : 80
            let start = max(0, span.location - reach)
            let window = NSRange(location: start, length: span.location - start)
            guard (strict ? strongHint : hint).firstMatch(in: text, range: window) != nil,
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

    // MARK: Character classes

    private static func isHex(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...70).contains(byte) || (97...102).contains(byte)
    }

    private static func isLetter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }

    /// Upper case, lower case and a digit, or a run of 16+ characters between `-`/`_`
    /// mixing letters and digits: what key generators produce. Hyphenated words such as
    /// `management-dashboard-v2` are neither.
    private static func generated(_ value: String) -> Bool {
        let bytes = value.utf8
        if bytes.contains(where: { (65...90).contains($0) }) && bytes.contains(where: { (97...122).contains($0) })
            && bytes.contains(where: { (48...57).contains($0) }) { return true }
        return value.split(whereSeparator: { $0 == "-" || $0 == "_" }).contains { run in
            run.utf8.count >= 16 && run.utf8.contains { isLetter($0) } && run.utf8.contains { (48...57).contains($0) }
        }
    }

    /// Splits letters into camelCase and `_`/`-` words. Identifiers such as
    /// `refreshAuthenticationToken` average well above three letters a word;
    /// random mixed-case text averages about two.
    private static func randomCase(_ value: String) -> Bool {
        var words = 0, letters = 0, previousLower = false, previousLetter = false
        for byte in value.utf8 {
            guard isLetter(byte) else { previousLetter = false; continue }
            let upper = (65...90).contains(byte)
            if !previousLetter || (upper && previousLower) { words += 1 }
            letters += 1
            previousLower = !upper
            previousLetter = true
        }
        return words > 0 && Double(letters) / Double(words) < 3.0
    }
}
