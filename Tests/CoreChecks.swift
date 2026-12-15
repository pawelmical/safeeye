import Foundation
import CryptoKit

@main
struct CoreChecks {
    static func main() async throws {
        var count = 0
        func check(_ passed: Bool, _ label: String) {
            guard passed else { fatalError("Failed check: " + label) }
            count += 1
        }
        let empty = Protected(key: SymmetricKey(size: .bits256))
        func scan(_ text: String) -> Finding { Scanner.scan(text, vault: empty) }
        let fill = String(repeating: "X", count: 40)
        let token = String(repeating: "aB3", count: 10)
        let fixtures = [
            ("ghp_" + fill, "GitHub"), ("github_pat_" + fill, "GitHub"),
            ("sk-proj-" + fill, "OpenAI"), ("sk-ant-" + fill, "Anthropic"),
            ("AKIA" + String(fill.prefix(16)), "AWS"), ("sk_test_" + fill, "Stripe"),
            ("cf_api_token=" + fill, "Cloudflare"),
            ("eyJ" + fill + "." + fill + "." + fill, "JWT"),
            ("Authorization: Bearer " + fill, "Bearer"),
            ("-----BEGIN OPENSSH PRIVATE KEY-----", "Private key"),
            ("-----BEGIN RSA PRIVATE KEY-----", "Private key"),
            ("PUSHOVER_TOKEN=" + token, "Pushover"), ("user_key=" + token, "Pushover"),
            ("AWS_SECRET_ACCESS_KEY=" + fill, "Configuration credential"),
            ("{\"password\":\"fabricated\"}", "Configuration credential"),
            ("access_token: " + fill, "Configuration credential")
        ]
        for (text, category) in fixtures {
            let item = scan("🌊 Łódź\n" + text + "\n終")
            check(item.verdict == .block && item.category == category, category)
            check(!String(describing: item).contains(fill), "no secret metadata")
        }
        for text in ["", "Hello, world!", "Łódź\n🦊", token,
                     "build_id=12345678-9abc-4def-b012-0123456789ab", "abcdef0123456789abcdef0123456789"] {
            check(scan(text).verdict == .allow, "ordinary text")
        }
        check(scan(String(repeating: "data ", count: 100_000) + fixtures[0].0).verdict == .block, "large tail")
        check(scan(String(repeating: "x", count: 1_048_577)).verdict == .review, "size limit")
        check(Scanner.entropy("abab") == 1 && Scanner.entropy("") == 0, "entropy")
        var vault = empty
        let secret = "🧪 synthetic\nvalue 42"
        try vault.add(secret)
        try vault.add(secret)
        check(vault.entries.count == 1, "deduplication")
        let encoded = try JSONEncoder().encode(vault.entries)
        check(!String(decoding: encoded, as: UTF8.self).contains("synthetic"), "fingerprints only")
        for text in [secret, "a" + secret + "z", secret + "z", "終" + secret] {
            check(vault.match(text) == .block, "embedded secret")
        }
        check(vault.match("unrelated") == .allow, "nonmatch")
        check(vault.match(String(repeating: "a", count: 110_000)) == .review, "bounded HMAC")
        let known = Scanner.scan(secret, vault: vault)
        let untouched = await Intelligence.refine(known, enabled: true) { _ in fatalError("model called for block") }
        check(untouched.verdict == .block, "no AI override")
        vault.remove(0)
        check(vault.match(secret) == .allow, "removal")
        let ambiguous = scan("auth credential near abcdefghijklmnopqrstuvwxyz012345")
        check(ambiguous.verdict == .review, "context plus entropy")
        let off = await Intelligence.refine(ambiguous, enabled: false) { _ in fatalError("disabled model") }
        check(off.verdict == .review, "AI disabled")
        let unavailable = await Intelligence.refine(ambiguous, enabled: true) { _ in throw CancellationError() }
        check(unavailable.verdict == .review, "model unavailable")
        let start = ContinuousClock.now
        let timeout = await Intelligence.refine(ambiguous, enabled: true, timeout: .milliseconds(20)) { _ in
            try await Task.sleep(for: .seconds(5))
            return true
        }
        check(timeout.verdict == .review && start.duration(to: .now) < .seconds(1), "model deadline")
        let high = await Intelligence.refine(ambiguous, enabled: true) { _ in true }
        check(high.verdict == .block, "model escalates")
        let low = await Intelligence.refine(ambiguous, enabled: true) { _ in false }
        check(low.verdict == .review, "no model allow")

        var policy = PastePolicy()
        check(policy.begin(repeated: true) == nil, "repeat")
        let ticket = policy.begin(repeated: false)!
        check(policy.begin(repeated: false) == nil, "rapid second paste")
        for bits in 0..<64 {
            let valid = policy.valid(ticket, sameProcess: bits & 1 != 0, sameWindow: bits & 2 != 0,
                sameFocus: bits & 4 != 0, sameClipboard: bits & 8 != 0,
                trusted: bits & 16 != 0, tapEnabled: bits & 32 != 0)
            check(valid == (bits == 63), "replay conditions")
        }
        policy.cancel()
        check(policy.begin(repeated: false) != ticket, "new ticket")
        check(!policy.valid(ticket, sameProcess: true, sameWindow: true, sameFocus: true,
            sameClipboard: true, trusted: true, tapEnabled: true), "stale result")
        print("PASS · \(count) core assertions")
        if CommandLine.arguments.contains("--model") {
            guard Intelligence.available else { print("SKIP · model unavailable"); return }
            guard let answer = try? await Intelligence.classify(.authentication) else { print("FAIL · local model request failed"); exit(1) }
            print("Local structured inference succeeded · escalation \(answer)")
        }
    }
}
