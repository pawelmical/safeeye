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
    private static let rules: [(String, NSRegularExpression)] = [
        ("Private key", #"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----"#),
        ("GitHub", #"(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})"#),
        ("Anthropic", #"sk-ant-[A-Za-z0-9_-]{20,}"#),
        ("OpenAI", #"sk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{20,}"#),
        ("AWS", #"(?:AKIA|ASIA)[A-Z0-9]{16}"#),
        ("Stripe", #"(?:sk|rk)_(?:live|test)_[a-zA-Z0-9]{16,}"#),
        ("JWT", #"eyJ[\w-]{5,}\.[\w-]{4,}\.[\w-]{4,}"#),
        ("Bearer", #"(?i)\bbearer[ \t]+[a-z0-9._~+/=-]{6,}"#),
        ("Pushover", #"(?i)\b(?:pushover[_ -]?(?:api[_ -]?)?(?:token|user[_ -]?key|key)|user_key|token|user)["']?\s*[:=]\s*["']?[a-z0-9]{30}\b"#),
        ("Cloudflare", #"(?i)\b(?:cf|cloudflare)[_ -]?(?:api[_ -]?)?(?:key|token)["']?\s*[:=]\s*["']?[^\s"',}]{8,}"#),
        ("Configuration credential", #"(?i)(?:\b|_)(?:api[_ -]?(?:key|token)|access[_ -]?token|password|passwd|secret(?:_access_key)?|authorization|pushover_token|user_key|session_token|token)["']?\s*[:=]\s*["']?[^\s"',}]{3,}"#)
    ].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }
    private static let candidate = try! NSRegularExpression(pattern: #"[A-Za-z0-9_+/=-]{20,256}"#)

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
        let range = NSRange(text.startIndex..., in: text)
        for (name, regex) in rules where regex.firstMatch(in: text, range: range) != nil {
            return Finding(verdict: .block, category: name, method: "Credential pattern")
        }
        let source = text as NSString
        var result: Finding?
        candidate.enumerateMatches(in: text, range: range) { match, _, stop in
            guard let span = match?.range else { return }
            let start = max(0, span.location - 80)
            let prefix = source.substring(with: NSRange(location: start, length: span.location - start)).lowercased()
            let hints = ["credential", "auth", "secret", "token", "password", "key", "pushover", "cloudflare", "login"]
            guard hints.contains(where: prefix.contains), entropy(source.substring(with: span)) >= 3.5 else { return }
            let context: Finding.Context = prefix.contains("example") ? .documentation :
                prefix.contains("deploy") ? .deployment : prefix.contains("auth") ? .authentication :
                prefix.contains("config") ? .configuration : .identifier
            result = Finding(verdict: .review, category: "Possible credential", method: "Context and entropy", context: context)
            stop.pointee = true
        }
        return result ?? Finding(verdict: .allow, category: "Plain text", method: "Local scan")
    }
}
