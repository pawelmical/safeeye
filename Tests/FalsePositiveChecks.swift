import Foundation
import CryptoKit

// Named scanner regression corpus. Every value is fabricated at runtime from
// fixed fragments. Failure output names the case, never its input.
// Usage: false-positive-checks [--report] [--tsv PATH]
//   --report  record mismatches without failing (baseline capture)
//   --tsv     write id, group, expected and actual verdict per case

struct Case {
    let id: String
    let group: String
    let expected: Verdict
    let input: String
    let rationale: String
    var protected: [String] = []
}

// Deterministic synthetic material. Not derived from any real credential.
struct Synthetic {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
    mutating func draw(_ alphabet: String, _ count: Int) -> String {
        let pool = Array(alphabet)
        var out = ""
        for _ in 0..<count { out.append(pool[Int(next() % UInt64(pool.count))]) }
        return out
    }
    mutating func mixed(_ count: Int) -> String {
        // Guarantee at least one digit so the value cannot look like an identifier.
        draw("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789", count - 1) + draw("0123456789", 1)
    }
    mutating func hex(_ count: Int) -> String { draw("0123456789abcdef", count) }
    mutating func upper(_ count: Int) -> String { draw("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567", count) }
    mutating func base64(_ count: Int) -> String {
        draw("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", count)
    }
    mutating func uuid() -> String { [hex(8), hex(4), "4" + hex(3), "8" + hex(3), hex(12)].joined(separator: "-") }
}

@main
struct FalsePositiveChecks {
    static func corpus() -> [Case] {
        var g = Synthetic(seed: 0x5afe_e7e5)
        let q = "\""
        // Provider-shaped synthetic values assembled from fragments.
        let github = "gh" + "p_" + g.mixed(36)
        let githubFine = "github" + "_pat_" + g.mixed(22) + "_" + g.mixed(59)
        let openai = "sk-" + "proj-" + g.mixed(48)
        let anthropic = "sk-" + "ant-" + "api03-" + g.mixed(48)
        let aws = "AK" + "IA" + g.upper(16)
        let stripe = "sk" + "_live_" + g.mixed(24)
        let jwt = "ey" + "J" + g.mixed(20) + "." + "ey" + "J" + g.mixed(30) + "." + g.mixed(43)
        let privateKey = "-----BEGIN " + "RSA PRIVATE KEY-----\n" + g.base64(64) + "\n-----END " + "RSA PRIVATE KEY-----"
        let pushA = g.mixed(30), pushB = g.mixed(30), pushC = g.mixed(30)
        let m24 = g.mixed(24), m32 = g.mixed(32), m40 = g.mixed(40)
        let hex32 = g.hex(32), hex40 = g.hex(40), hex64 = g.hex(64), hex24 = g.hex(24)
        let uuid = g.uuid(), uuid2 = g.uuid()
        let basic = g.base64(28) + "=="
        let integrity = "sha512-" + g.base64(86) + "=="
        let protectedValue = "Synthetic-Protected-" + g.mixed(12)

        var cases: [Case] = []
        func add(_ id: String, _ group: String, _ expected: Verdict, _ input: String, _ why: String,
                 protected: [String] = []) {
            cases.append(Case(id: id, group: group, expected: expected, input: input, rationale: why, protected: protected))
        }

        // MARK: SRC · source declarations and references without literal secrets
        add("SRC-01-swift-typed-let", "SRC", .allow, "let token: String", "Swift type annotation")
        add("SRC-02-swift-optional-var", "SRC", .allow, "var password: String?", "Swift optional type annotation")
        add("SRC-03-swift-nil", "SRC", .allow, "let token = nil", "null literal")
        add("SRC-04-swift-call", "SRC", .allow, "let password = getPassword()", "function call without arguments")
        add("SRC-05-swift-environment", "SRC", .allow, "let token = ProcessInfo.processInfo.environment[\"TOKEN\"]", "Swift environment lookup")
        add("SRC-06-js-process-env", "SRC", .allow, "const token = process.env.API_TOKEN", "Node environment lookup")
        add("SRC-07-js-call", "SRC", .allow, "const password = getPassword()", "function call without arguments")
        add("SRC-08-js-member", "SRC", .allow, "const apiKey = config.apiKey", "member reference")
        add("SRC-09-py-getenv", "SRC", .allow, "password = os.getenv(\"PASSWORD\")", "Python environment lookup")
        add("SRC-10-py-none", "SRC", .allow, "token = None", "null literal")
        add("SRC-11-js-null", "SRC", .allow, "token = null", "null literal")
        add("SRC-12-py-optional", "SRC", .allow, "token: Optional[str]", "Python type annotation")
        add("SRC-13-java-field", "SRC", .allow, "private String password;", "Java field declaration")
        add("SRC-14-java-getenv", "SRC", .allow, "String token = System.getenv(\"TOKEN\");", "Java environment lookup")
        add("SRC-15-rust-env-var", "SRC", .allow, "let token = std::env::var(\"TOKEN\");", "Rust environment lookup")
        add("SRC-16-ts-typed-env-fallback", "SRC", .allow, "const token: string = process.env.TOKEN ?? \"\";", "TypeScript env lookup with empty fallback")
        add("SRC-17-swift-try-call-label", "SRC", .allow, "let password: String = try keychain.password(for: account)", "call with labelled identifier argument")
        add("SRC-18-py-self-assign", "SRC", .allow, "        self.password = password", "member assigned from same-named parameter")
        add("SRC-19-kotlin-buildconfig", "SRC", .allow, "val token = BuildConfig.API_TOKEN", "constant reference")
        add("SRC-20-go-getenv", "SRC", .allow, "token := os.Getenv(\"TOKEN\")", "Go environment lookup")
        add("SRC-21-ruby-env-fetch", "SRC", .allow, "api_key = ENV.fetch(\"API_KEY\")", "Ruby environment lookup")
        add("SRC-22-csharp-env", "SRC", .allow, "var password = Environment.GetEnvironmentVariable(\"DB_PASSWORD\");", "C# environment lookup")
        add("SRC-23-swift-struct", "SRC", .allow, "struct Credentials {\n    let token: String\n    let password: String\n}", "multiline type annotations")
        add("SRC-24-ts-interface", "SRC", .allow, "interface Session {\n  token: string;\n  password?: string;\n}", "TypeScript interface")
        add("SRC-25-py-def-annotations", "SRC", .allow, "def login(username: str, password: str) -> None:", "parameter annotations")
        add("SRC-26-swift-keychain-identifiers", "SRC", .allow, "// Store the key in the keychain\nlet attributes = kSecAttrAccessibleWhenUnlockedThisDeviceOnly", "long letter-only API identifier near 'key'")
        add("SRC-27-js-this-assign", "SRC", .allow, "  this.token = token;", "member assigned from same-named parameter")
        add("SRC-28-py-environ", "SRC", .allow, "token = os.environ[\"GITHUB_TOKEN\"]", "Python environment lookup")
        add("SRC-29-rust-env-question", "SRC", .allow, "let token = env::var(\"API_TOKEN\")?;", "Rust environment lookup with ?")
        add("SRC-30-ts-constructor", "SRC", .allow, "constructor(private readonly password: string, token: string) {}", "constructor parameter annotations")

        add("SRC-31-py-settings", "SRC", .allow, "password = settings.DB_PASSWORD", "settings reference")
        add("SRC-32-ts-env-bracket", "SRC", .allow, "const token = process.env[\"API_TOKEN\"];", "bracketed process.env lookup")

        // MARK: DOC · documentation and placeholders
        add("DOC-01-env-your-api-key", "DOC", .allow, "API_KEY=YOUR_API_KEY", "YOUR_ placeholder")
        add("DOC-02-env-your-api-token", "DOC", .allow, "API_TOKEN=YOUR_API_TOKEN", "YOUR_ placeholder")
        add("DOC-03-angle-password", "DOC", .allow, "password=<YOUR_PASSWORD>", "angle-bracket placeholder")
        add("DOC-04-angle-token", "DOC", .allow, "token=<TOKEN>", "angle-bracket placeholder")
        add("DOC-05-bearer-angle", "DOC", .allow, "Authorization: Bearer <TOKEN>", "header with placeholder")
        add("DOC-06-bearer-example", "DOC", .allow, "Bearer example", "exact placeholder word")
        add("DOC-07-replace-me", "DOC", .allow, "password=REPLACE_ME", "REPLACE_ME placeholder")
        add("DOC-08-shell-braced", "DOC", .allow, "api_key=${API_KEY}", "shell interpolation")
        add("DOC-09-shell-dollar", "DOC", .allow, "token=$TOKEN", "shell variable")
        add("DOC-10-template-spaced", "DOC", .allow, "password={{ password }}", "template variable")
        add("DOC-11-gha-secret", "DOC", .allow, "    with:\n      token: ${{ secrets.GITHUB_TOKEN }}", "GitHub Actions expression")
        add("DOC-12-json-your", "DOC", .allow, "{\"api_key\": \"<your-api-key>\"}", "quoted angle placeholder")
        add("DOC-13-curl-header-var", "DOC", .allow, "curl -H \"Authorization: Bearer $API_TOKEN\" https://api.example.invalid/v1/items", "header with shell variable")
        add("DOC-14-env-your-lower", "DOC", .allow, "STRIPE_API_KEY=your_stripe_api_key", "lowercase your_ placeholder")
        add("DOC-15-yaml-masked", "DOC", .allow, "password: xxxxxxxx", "masked placeholder")
        add("DOC-16-quoted-angle", "DOC", .allow, "token = \"<TOKEN>\"", "quoted placeholder")
        add("DOC-17-prose", "DOC", .allow, "Set `API_TOKEN` to your token before running the script.", "prose without assignment")
        add("DOC-18-export-quoted-var", "DOC", .allow, "export API_TOKEN=\"${API_TOKEN}\"", "quoted shell interpolation")
        add("DOC-19-template-compact", "DOC", .allow, "password={{password}}", "compact template variable")
        add("DOC-20-bearer-prose", "DOC", .allow, "Requests use bearer authentication over TLS.", "prose word after bearer")

        // MARK: IDN · harmless identifiers and structured data
        add("IDN-01-uuid", "IDN", .allow, "Created order " + uuid + " for customer 42", "ordinary UUID")
        add("IDN-02-git-commit", "IDN", .allow, "commit " + hex40 + "\nAuthor: Dev <dev@example.invalid>\n\n    fix keychain lookup", "git commit hash")
        add("IDN-03-checksum", "IDN", .allow, "SHA256 (SafeEye.zip) = " + hex64, "checksum")
        add("IDN-04-request-id", "IDN", .allow, "X-Request-ID: " + uuid, "request ID")
        add("IDN-05-traceparent", "IDN", .allow, "traceparent: 00-" + hex32 + "-" + g.hex(16) + "-01", "W3C trace ID")
        add("IDN-06-object-id", "IDN", .allow, "{\"_id\": \"" + hex24 + "\", \"count\": 42}", "database ID")
        add("IDN-07-css-colors", "IDN", .allow, ".button { color: #1e90ff; background: #ff6347; border-color: #333; }", "CSS colors")
        add("IDN-08-integrity", "IDN", .allow, "\"integrity\": \"" + integrity + "\"", "package integrity hash")
        add("IDN-09-log-auth-request", "IDN", .allow, "2026-12-16T06:55:29Z INFO auth service request_id=" + hex32 + " latency=12ms", "hex request ID in a log near 'auth'")
        add("IDN-10-uuid-after-login", "IDN", .allow, "// login handler\nlet sessionID = UUID(uuidString: \"" + uuid2 + "\")", "UUID after a comment containing login")
        add("IDN-11-user-identifier", "IDN", .allow, "{\"userId\": \"" + pushC + "\"}", "30-character user identifier without Pushover context")
        add("IDN-12-primary-key", "IDN", .allow, "CREATE TABLE sessions (id CHAR(32) PRIMARY KEY); -- e.g. " + hex32, "hex ID near SQL key")
        add("IDN-13-camel-identifier", "IDN", .allow, "// token refresh\nfunc refreshAuthenticationTokenIfNeededForCurrentSession() {}", "long letter-only identifier")
        add("IDN-14-disk-identifier", "IDN", .allow, "let label = \"disk-usage-monitoring-service-v2\"", "kebab identifier containing sk-")
        add("IDN-15-image-digest", "IDN", .allow, "image: ghcr.io/example/app@sha256:" + hex64, "container digest")
        add("IDN-16-build-uuid", "IDN", .allow, "build_id=" + uuid, "build identifier")
        add("IDN-17-user-id-30", "IDN", .allow, "user_id=" + pushC, "30-character user_id without Pushover context")

        // MARK: PSH · Pushover
        add("PSH-01-pushover-token", "PSH", .block, "pushover_token=" + pushA, "explicit Pushover key")
        add("PSH-02-pushover-user-key", "PSH", .block, "PUSHOVER_USER_KEY=" + pushB, "explicit Pushover user key")
        add("PSH-03-pushover-api-token", "PSH", .block, "pushover_api_token: " + pushA, "explicit Pushover API token")
        add("PSH-04-user-key", "PSH", .block, "user_key=" + pushB, "user_key assignment")
        add("PSH-05-curl-context", "PSH", .block, "curl -s --form-string \"token=" + pushA + "\" --form-string \"user=" + pushB + "\" https://api.pushover.net/1/messages.json", "token and user in Pushover context")
        add("PSH-06-user-no-context", "PSH", .review, "user=" + pushB, "Pushover-shaped user parameter without context")
        add("PSH-07-token-no-context", "PSH", .block, "token=" + pushA, "literal token assignment")
        add("PSH-08-registered-bare", "PSH", .block, "Here: " + pushA, "registered value without context", protected: [pushA])
        add("PSH-09-json-context", "PSH", .block, "{\"pushover\": {\"user\": \"" + pushB + "\"}}", "user in Pushover JSON")
        add("PSH-10-user-only-context", "PSH", .block, "# Pushover\nuser=" + pushB, "user with Pushover comment")

        // MARK: POS · synthetic credential positives
        add("POS-01-github-pat", "POS", .block, github, "GitHub PAT")
        add("POS-02-github-fine", "POS", .block, githubFine, "GitHub fine-grained PAT")
        add("POS-03-openai", "POS", .block, "OPENAI_API_KEY=" + openai, "OpenAI key")
        add("POS-04-anthropic", "POS", .block, anthropic, "Anthropic key")
        add("POS-05-aws", "POS", .block, "aws_access_key_id = " + aws, "AWS access key ID")
        add("POS-06-stripe", "POS", .block, stripe, "Stripe live key")
        add("POS-07-jwt", "POS", .block, "id_token " + jwt, "JWT")
        add("POS-08-private-key", "POS", .block, privateKey, "private key")
        add("POS-09-bearer-header", "POS", .block, "Authorization: Bearer " + m40, "bearer header")
        add("POS-10-swift-literal", "POS", .block, "let password = \"Synthetic-Pass-2026\"", "Swift literal password")
        add("POS-11-js-literal", "POS", .block, "const apiKey = " + q + m32 + q, "JS literal key")
        add("POS-12-swift-typed-literal", "POS", .block, "let token: String = " + q + m24 + q, "typed literal")
        add("POS-13-py-getenv-default", "POS", .block, "password = os.getenv(\"PASSWORD\", \"FallbackSecret9\")", "literal default in env lookup")
        add("POS-14-env-dotted", "POS", .block, "DB_PASSWORD=correct.horse", "dotted .env value without spacing")
        add("POS-15-ini-same-word", "POS", .block, "password = password", "INI literal equal to the key")
        add("POS-16-example-prefix", "POS", .block, "password=example123", "value containing example")
        add("POS-17-yaml-access-token", "POS", .block, "access_token: " + m40, "YAML literal token")
        add("POS-18-cloudflare", "POS", .block, "cloudflare_api_token=" + m40, "Cloudflare token")
        add("POS-19-basic-auth", "POS", .block, "Authorization: Basic " + basic, "basic credentials")
        add("POS-20-labelled-argument", "POS", .block, "client.connect(password: \"Synthetic-Pass-77\")", "literal labelled argument")
        add("POS-21-aws-secret", "POS", .block, "AWS_SECRET_ACCESS_KEY=" + m40, "AWS secret")
        add("POS-22-member-literal", "POS", .block, "self.password = \"Synthetic-Pass-123\"", "member literal")
        add("POS-23-entropy-review", "POS", .review, "my secret value is " + m32, "credential context and entropy")
        add("POS-24-hex-strong-hint", "POS", .review, "the api token is " + hex40, "hex next to a strong hint")
        add("POS-25-test-prefix", "POS", .block, "api_key=test_" + m24, "value containing test")
        add("POS-26-protected-plain", "POS", .block, "notes " + protectedValue + " end", "registered value", protected: [protectedValue])

        // MARK: MIX · mixed inputs, nothing harmless may mask a credential
        add("MIX-01-type-then-github", "MIX", .block, "let token: String\nlet header = \"" + github + "\"", "type declaration then PAT")
        add("MIX-02-env-then-literal", "MIX", .block, "let token = ProcessInfo.processInfo.environment[\"TOKEN\"]\nlet password = \"Synthetic-Pass-9\"", "env lookup then literal")
        add("MIX-03-placeholder-then-key", "MIX", .block, "API_KEY=YOUR_API_KEY\n" + privateKey, "placeholder then private key")
        add("MIX-04-example-comment-token", "MIX", .block, "// example configuration\nlet key = \"" + openai + "\"", "example comment then provider token")
        add("MIX-05-id-then-protected", "MIX", .block, "request_id=" + uuid + "\nnote " + protectedValue, "identifier then registered value", protected: [protectedValue])
        add("MIX-06-placeholder-and-real", "MIX", .block, "API_KEY=YOUR_API_KEY\nAPI_TOKEN=" + m40, "placeholder and literal")
        add("MIX-07-same-line", "MIX", .block, "token = nil; password = \"Synthetic-Pass-1\"", "two candidates on one line")
        add("MIX-08-different-lines", "MIX", .block, "token = None\npassword = None\napi_key = \"" + m32 + "\"", "harmless lines then literal")
        add("MIX-09-call-literal-arg", "MIX", .block, "login(user, password=\"Synthetic-Pass-3\")", "call with literal argument")
        add("MIX-10-quoted-ref-protected", "MIX", .block, "token = \"${API_TOKEN}\"", "registered value that looks like a reference", protected: ["${API_TOKEN}"])
        add("MIX-11-bearer-placeholder-and-real", "MIX", .block, "Authorization: Bearer <TOKEN>\nAuthorization: Bearer " + m40, "placeholder header then real header")
        add("MIX-12-example-then-jwt", "MIX", .block, "Bearer example\n" + jwt, "placeholder bearer then JWT")
        add("MIX-13-annotation-default-literal", "MIX", .block, "def connect(password: str = \"Synthetic-Pass-4\"):", "annotation with literal default")
        add("MIX-14-uuid-then-stripe", "MIX", .block, "trace " + uuid + " " + stripe, "UUID then Stripe key")
        add("MIX-15-env-literal-fallback", "MIX", .block, "const token = process.env.TOKEN ?? \"SyntheticFallback5\"", "env lookup with literal fallback")
        add("MIX-16-placeholder-prefix-tail", "MIX", .block, "password = \"<YOUR_PASSWORD> SyntheticTail7\"", "placeholder followed by more text")
        add("MIX-17-harmless-then-review", "MIX", .review, "let token = nil\nmy secret value is " + m32, "harmless line does not suppress review")
        add("MIX-18-ref-then-github-same-line", "MIX", .block, "const apiKey = config.apiKey // " + github, "reference with PAT in comment")
        add("MIX-19-env-name-is-token", "MIX", .block, "token = os.getenv(\"" + github + "\")", "provider token as env name")
        add("MIX-20-user-review-then-block", "MIX", .block, "user=" + pushB + "\npassword=Synthetic-Pass-12", "review candidate then literal")

        add("MIX-21-dollar-mixed-case", "MIX", .block, "password=$Summer2024", "mixed-case value after $ is not an env variable")
        add("MIX-22-angle-with-digits", "MIX", .block, "password=<Summer2024>", "angle brackets around a value with digits")
        add("MIX-23-properties-dotted", "MIX", .block, "db.password = Correct.Horse", "properties value that looks like a member")
        add("MIX-24-ini-dotted", "MIX", .block, "password = Correct.Horse", "INI value that looks like a reference")
        add("MIX-25-properties-same-word", "MIX", .block, "db.password = password", "properties literal equal to the key")
        add("MIX-26-long-mask", "MIX", .block, "api_key=" + String(repeating: "x", count: 40), "long run is not treated as a short mask")

        add("MIX-27-template-with-digits", "MIX", .block, "password={{Summer2024}}", "braces around a value with digits")

        add("MIX-28-prose-my-dotted", "MIX", .block, "my password = Correct.Horse", "prose 'my' is not a declaration")

        // MARK: EDGE · Unicode, multiline, boundaries and malformed input
        add("EDGE-01-empty", "EDGE", .allow, "", "empty input")
        add("EDGE-02-whitespace", "EDGE", .allow, " \n\t\r\n ", "whitespace only")
        add("EDGE-03-crlf-harmless", "EDGE", .allow, "let token: String\r\nlet password = getPassword()\r\n", "CRLF harmless")
        add("EDGE-04-crlf-literal", "EDGE", .block, "password=Synthetic-Pass-8\r\n", "CRLF literal")
        add("EDGE-05-unicode-literal", "EDGE", .block, "password = \"zażółćGęśląJaźń42\"", "Unicode literal")
        add("EDGE-06-unicode-harmless", "EDGE", .allow, "// Łódź 🦊\nlet token: String // 終", "Unicode around declaration")
        add("EDGE-07-unterminated", "EDGE", .block, "password = \"Synthetic-Unterminated", "unterminated quote")
        add("EDGE-08-key-at-end", "EDGE", .allow, "password=", "key without value")
        add("EDGE-09-long-line", "EDGE", .block, "let token = nil; " + String(repeating: "a", count: 600) + "; password = \"Synthetic-Pass-10\"", "literal after long harmless line")
        add("EDGE-10-oversize-reference", "EDGE", .block, "let token = a." + String(repeating: "b", count: 700) + "()", "expression beyond inspection bound")
        add("EDGE-11-nul", "EDGE", .block, "token = nil\u{0}\npassword = \"Synthetic-Pass-11\"", "NUL between lines")
        add("EDGE-12-zero-width", "EDGE", .block, "password = \"Syn\u{200B}thetic-Pass-13\"", "zero-width character in literal")
        add("EDGE-13-large-source-tail", "EDGE", .block, String(repeating: "let token: String\nvar password: String?\n", count: 20_000) + github, "large harmless source then PAT")
        add("EDGE-14-size-limit", "EDGE", .review, String(repeating: "x", count: 1_048_577), "size limit")
        add("EDGE-15-tab-separated", "EDGE", .allow, "let\ttoken:\tString", "tabs around annotation")
        return cases
    }

    static func main() throws {
        let args = CommandLine.arguments
        let report = args.contains("--report")
        let key = SymmetricKey(data: Data(repeating: 7, count: 32))
        var rows = ["id\tgroup\texpected\tactual\tcategory"]
        var failures = 0, counts = [String: Int]()
        let all = corpus()
        precondition(Set(all.map(\.id)).count == all.count, "duplicate case id")
        for item in all {
            var vault = Protected(key: key)
            for value in item.protected { try vault.add(value) }
            let finding = Scanner.scan(item.input, vault: vault)
            counts[item.group, default: 0] += 1
            rows.append("\(item.id)\t\(item.group)\t\(item.expected)\t\(finding.verdict)\t\(finding.category)")
            if finding.verdict != item.expected {
                failures += 1
                print("FAIL \(item.id) [\(item.group)] expected \(item.expected) got \(finding.verdict) (\(finding.category)) · \(item.rationale)")
            }
        }
        if let index = args.firstIndex(of: "--tsv"), index + 1 < args.count {
            try (rows.joined(separator: "\n") + "\n").write(toFile: args[index + 1], atomically: true, encoding: .utf8)
        }
        let groups = counts.keys.sorted().map { "\($0) \(counts[$0]!)" }.joined(separator: ", ")
        print("\(failures == 0 ? "PASS" : "MISMATCH") · \(all.count - failures)/\(all.count) scanner scenarios · \(groups)")
        if failures > 0 && !report { exit(1) }
    }
}
