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
        add("MIX-23-properties-dotted", "MIX", .review, "db.password = Correct.Horse", "spaced reference without code evidence is ambiguous (was BLOCK before independent review)")
        add("MIX-24-ini-dotted", "MIX", .review, "password = Correct.Horse", "spaced reference without code evidence is ambiguous (was BLOCK before independent review)")
        add("MIX-25-properties-same-word", "MIX", .block, "db.password = password", "properties literal equal to the key")
        add("MIX-26-long-mask", "MIX", .block, "api_key=" + String(repeating: "x", count: 40), "long run is not treated as a short mask")

        add("MIX-27-template-with-digits", "MIX", .block, "password={{Summer2024}}", "braces around a value with digits")

        add("MIX-28-prose-my-dotted", "MIX", .review, "my password = Correct.Horse", "prose is not a declaration; never ALLOW (was BLOCK before independent review)")

        // MARK: AUD · independent security review findings (paired comparisons)
        let audKey = g.mixed(30)
        let genericSk = g.mixed(40)
        // Placeholder grammar: documentation forms versus plausible passwords.
        add("AUD-01-quoted-your-passphrase", "AUD", .block, "password=\"your-private-passphrase\"", "YOUR-prefixed literal outside the placeholder vocabulary")
        add("AUD-02-json-your-passphrase", "AUD", .block, "{\"password\": \"your-private-passphrase\"}", "JSON literal starting with your-")
        add("AUD-03-quoted-angle-words", "AUD", .block, "password=\"<Blue.Cactus>\"", "angle brackets around arbitrary words")
        add("AUD-04-unquoted-angle-words", "AUD", .block, "password=<Blue.Cactus>", "unquoted angle brackets around arbitrary words")
        add("AUD-05-quoted-angle-synthetic", "AUD", .block, "password=\"<Synthetic.Pass>\"", "angle brackets around a literal")
        add("AUD-06-quoted-angle-doc", "AUD", .allow, "password=\"<YOUR_PASSWORD>\"", "documented placeholder in quotes")
        add("AUD-07-quoted-dollar-digits", "AUD", .block, "password=\"$TEST987654\"", "variable-shaped literal with digits")
        add("AUD-08-unquoted-dollar-digits", "AUD", .block, "password=$TEST987654", "unquoted variable-shaped literal with digits")
        add("AUD-09-sql-single-quoted", "AUD", .block, "CREATE USER demo WITH PASSWORD = '$TEST123456'", "SQL string literal")
        add("AUD-10-single-quoted-variable", "AUD", .review, "password='$API_PASSWORD'", "single quotes suppress shell interpolation")
        add("AUD-11-double-quoted-variable", "AUD", .allow, "password=\"$API_PASSWORD\"", "double-quoted shell interpolation")
        add("AUD-12-your-random-passphrase", "AUD", .block, "password=YOUR_RANDOM-PASSPHRASE", "YOUR-prefixed literal with mixed separators")
        add("AUD-13-your-password-here", "AUD", .allow, "password=YOUR_PASSWORD_HERE", "documented YOUR_ placeholder")
        add("AUD-14-changeme", "AUD", .review, "password=changeme", "common default password is ambiguous")
        add("AUD-15-change-me-upper", "AUD", .review, "password=CHANGE_ME", "change-me marker is ambiguous")
        add("AUD-16-replace-with", "AUD", .allow, "password=REPLACE_WITH_YOUR_PASSWORD", "explicit replacement marker")
        add("AUD-17-single-quoted-braced", "AUD", .review, "password = '${DB_PASSWORD}'", "single-quoted braced variable")
        add("AUD-18-double-quoted-braced", "AUD", .allow, "password = \"${DB_PASSWORD}\"", "double-quoted braced variable")
        // Source-code evidence: whitespace, keywords and references.
        add("AUD-19-call-unspaced", "AUD", .block, "password=Winter(Summer)", "call-shaped value without spaces")
        add("AUD-20-call-spaced", "AUD", .review, "password = Winter(Summer)", "whitespace alone is not code evidence")
        add("AUD-21-dotted-spaced", "AUD", .review, "password = app.Synthetic123", "common root alone is not code evidence")
        add("AUD-22-dotted-unspaced", "AUD", .block, "password=app.Synthetic123", "dotted configuration literal")
        add("AUD-23-dotted-declared", "AUD", .allow, "let password = app.Synthetic123", "Swift declaration with reference")
        add("AUD-24-prose-private", "AUD", .review, "my private password = Hidden.Synthetic123", "keyword inside prose is not a declaration")
        add("AUD-25-comment-then-assignment", "AUD", .review, "// private key setup; password = Correct.Horse", "keyword in an earlier statement")
        add("AUD-26-modifier-declaration", "AUD", .allow, "    private let password = Hidden.secretValue", "modifier and declaration keyword")
        add("AUD-27-semicolon-literal", "AUD", .block, "password=nil;Synthetic2026!", "semicolon inside a configuration value")
        add("AUD-28-declared-semicolon", "AUD", .allow, "let password = nil; let retries = 3", "statement separator in declared code")
        add("AUD-29-slashes-literal", "AUD", .block, "password=nil//Synthetic987", "double slash inside a configuration value")
        add("AUD-30-comma-literal", "AUD", .block, "password=null,Synthetic987", "comma inside a configuration value")
        add("AUD-31-capitalised-mirror", "AUD", .review, "password = Corp.Password", "capitalised word pair is not a mirrored symbol")
        add("AUD-32-call-literal-arg", "AUD", .block, "password = Synthetic(2026)", "call with literal argument")
        add("AUD-33-yaml-type-word", "AUD", .review, "password: String", "type name without code evidence")
        add("AUD-34-boolean", "AUD", .allow, "password=true", "boolean is not a credential (reviewer finding rejected)")
        add("AUD-35-dotenv-process-env", "AUD", .allow, "password=process.env.SYNTHETIC", "full env lookup expression (reviewer finding rejected)")
        add("AUD-36-comment-after-null", "AUD", .allow, "token = None  # rotated weekly", "spaced hash comment after null")
        // Bearer values.
        add("AUD-37-bearer-short-word", "AUD", .review, "Bearer syntheticpass", "short bearer value without prose context")
        add("AUD-38-auth-bearer-short-word", "AUD", .block, "Authorization: Bearer syntheticpass", "header literal")
        add("AUD-39-bearer-prose", "AUD", .allow, "Use the bearer token scheme for API calls.", "documentation prose")
        add("AUD-40-curl-single-quoted-header", "AUD", .block, "curl -H 'Authorization: Bearer syntheticpass' https://api.example.invalid", "quoted header literal")
        // Provider prefixes and boundaries.
        add("AUD-41-url-encoded-space", "AUD", .block, "https://example.invalid/?header=Bearer%20sk-" + "proj-" + audKey, "OpenAI key after %20")
        add("AUD-42-digit-joined-anthropic", "AUD", .block, "prefix123sk-" + "ant-" + audKey, "Anthropic key after digits")
        add("AUD-43-letter-joined-openai", "AUD", .block, "abcsk-" + "proj-" + audKey, "distinctive OpenAI prefix embedded after letters")
        add("AUD-44-letter-joined-anthropic", "AUD", .block, "abcsk-" + "ant-" + audKey, "distinctive Anthropic prefix embedded after letters")
        add("AUD-45-encoded-equals-generic", "AUD", .block, "OPENAI_KEY%3Dsk-" + genericSk, "generic key after %3D")
        add("AUD-46-json-provider", "AUD", .block, "{\"data\":\"sk-" + "proj-" + audKey + "\"}", "provider key inside JSON punctuation")
        add("AUD-47-multiline-provider", "AUD", .block, "settings:\n  value: >\n    sk-" + "ant-" + audKey, "provider key on a continuation line")
        add("AUD-48-parenthesised-generic", "AUD", .block, "(sk-" + genericSk + ")", "generic key in parentheses")
        add("AUD-49-kebab-words", "AUD", .allow, "task-proj-management-dashboard-v2 risk-assessment-pipeline-configuration", "ordinary words containing sk-")
        // Entropy: strong versus weak context.
        add("AUD-50-api-key-letters", "AUD", .review, "API key is AbCdEfGhIjKlMnOpQrStUvWxYz", "random-case letters after a strong hint")
        add("AUD-51-secret-letters", "AUD", .review, "secret is AbCdEfGhIjKlMnOpQrStUvWxYz", "random-case letters after a strong hint")
        add("AUD-52-no-hint-letters", "AUD", .allow, "note AbCdEfGhIjKlMnOpQrStUvWxYz", "entropy alone never triggers")
        add("AUD-53-identifier-strong-hint", "AUD", .allow, "// token handling\nlet handler = makeAuthenticationTokenRefresher", "code identifier after a strong hint")
        add("AUD-54-uuid-after-login", "AUD", .allow, "login 123e4567-e89b-12d3-a456-426614174000", "UUID after login (reviewer finding rejected)")
        add("AUD-55-pushover-user-review", "AUD", .review, "user=" + audKey, "Pushover-shaped user without context stays REVIEW")
        // Registered secrets and mixed inputs.
        add("AUD-56-registered-placeholder", "AUD", .block, "password=\"<YOUR_PASSWORD>\"", "registered value overrides placeholder", protected: ["<YOUR_PASSWORD>"])
        add("AUD-57-registered-changeme", "AUD", .block, "password=changeme", "registered value overrides review", protected: ["changeme"])
        add("AUD-58-review-then-github", "AUD", .block, "password = app.Synthetic123\n" + github, "ambiguous assignment does not hide a PAT")
        add("AUD-59-review-then-literal", "AUD", .block, "password = Winter(Summer)\npassword=Winter(Summer)", "ambiguous assignment does not hide a literal")
        add("AUD-60-declaration-then-passphrase", "AUD", .block, "let password = getPassword()\npassword=\"your-private-passphrase\"", "harmless declaration then literal")
        add("AUD-61-type-then-ambiguous", "AUD", .review, "let token: String\npassword = app.Synthetic123", "harmless declaration then ambiguous value")
        add("AUD-62-json-null-then-key", "AUD", .allow, "{\"password\": null, \"retries\": 3}", "comma separates JSON entries after a quoted key")
        add("AUD-63-json-null-then-literal", "AUD", .block, "{\"password\": null, \"token\": \"Synthetic987\"}", "null entry does not hide the next literal")

        // Second review: trailing content after a harmless prefix needs a real syntactic boundary.
        add("AUD-64-paren-tail", "AUD", .block, "password=nil)Synthetic2026!", "unmatched ) is not a boundary")
        add("AUD-65-bracket-tail", "AUD", .block, "password=null]Synthetic2026!", "unmatched ] is not a boundary")
        add("AUD-66-brace-tail", "AUD", .block, "password=true}Synthetic2026!", "unmatched } is not a boundary")
        add("AUD-67-quote-tail", "AUD", .block, "password=\"$TEST\"Synthetic2026!", "text joined to a closing quote")
        add("AUD-68-placeholder-paren-tail", "AUD", .block, "password=example)Synthetic42", "placeholder prefix with trailing literal")
        add("AUD-69-bearer-sentence", "AUD", .review, "Bearer syntheticpass for testing", "a following word is not prose evidence")
        add("AUD-70-embedded-lower-digit", "AUD", .block, "abcsk-" + "proj-" + String(repeating: "ab3", count: 10), "distinctive prefix with a long letter-digit run")
        add("AUD-71-call-closer", "AUD", .allow, "connect(password=nil)", "closing parenthesis of an open call")
        add("AUD-72-call-closer-chain", "AUD", .allow, "connect(password=nil).retry()", "closer followed by punctuation")
        add("AUD-73-call-closer-tail", "AUD", .block, "connect(password=nil)Synthetic2026", "closer joined to trailing text")
        add("AUD-74-json-null-closer", "AUD", .allow, "{\"password\": null}", "closing brace of an open object")
        add("AUD-75-object-null", "AUD", .allow, "const options = { password: null }", "object literal with null")
        add("AUD-76-quote-then-space", "AUD", .allow, "password=\"$TEST\" ./run.sh", "whitespace after the closing quote")
        add("AUD-77-quote-then-semicolon", "AUD", .allow, "export TOKEN=\"${TOKEN}\";", "semicolon after the closing quote")
        add("AUD-78-enclosing-quote-tail", "AUD", .block, "echo \"password=nil\"Synthetic2026", "enclosing quote joined to trailing text")
        add("AUD-79-bearer-prose-term", "AUD", .allow, "Requests use bearer authentication for testing.", "prose term after bearer")
        add("AUD-80-quote-dot-tail", "AUD", .block, "password=\"$TEST\".Synthetic2026", "shell concatenation after a closing quote")
        add("AUD-81-comma-space-tail", "AUD", .block, "{\"password\": null, Synthetic2026}", "spaces after a comma are not a new entry")
        add("AUD-82-unmatched-closer-space", "AUD", .block, "password=nil) Synthetic2026!", "closer without an opener")
        add("AUD-83-call-next-argument", "AUD", .allow, "connect(password=None, retries=3)", "comma followed by the next keyword argument")
        add("AUD-84-nested-closer-tail", "AUD", .block, "f(g(password=nil))Synthetic2026", "consecutive closers followed by joined text")
        add("AUD-85-nested-closer", "AUD", .allow, "f(g(password=nil))", "consecutive closers at the end of a call")
        add("AUD-86-trailing-comma", "AUD", .allow, "const options = { password: null, }", "trailing comma before the closing brace")
        add("AUD-87-trailing-comma-tail", "AUD", .block, "const options = { password: null, Synthetic2026 }", "bare word after a comma is not a new entry")
        // Third review: a comma after a closing quote is part of a shell word unless context says otherwise.
        add("AUD-88-export-variable-comma", "AUD", .block, "export PASSWORD=\"$TEST\",Synthetic2026!", "shell keeps text joined after the quote")
        add("AUD-89-placeholder-comma", "AUD", .block, "PASSWORD=\"example\",Synthetic2026!", "placeholder followed by a joined suffix")
        add("AUD-90-braced-variable-comma", "AUD", .block, "PASSWORD=\"${TEST}\",Synthetic2026!", "braced variable followed by a joined suffix")
        add("AUD-91-placeholder-comma-digits", "AUD", .block, "PASSWORD=\"example\",12345678", "numeric suffix after the quote")
        add("AUD-92-enclosing-comma", "AUD", .block, "echo \"password=nil\",Synthetic2026", "enclosing quote followed by a joined suffix")
        add("AUD-93-placeholder-comma-space", "AUD", .review, "PASSWORD=\"example\", Synthetic2026!", "comma without context is ambiguous")
        add("AUD-94-placeholder-comma-end", "AUD", .allow, "PASSWORD=\"example\",", "nothing follows the comma")
        add("AUD-95-json-quoted-variable", "AUD", .allow, "{\"token\": \"${TOKEN}\", \"retries\": 3}", "JSON entries after a quoted variable")
        add("AUD-96-json-compact", "AUD", .allow, "{\"password\":\"example\",\"retries\":3}", "compact JSON entries")
        add("AUD-97-call-keyword-args", "AUD", .allow, "connect(password=\"${PASSWORD}\", retries=3)", "keyword arguments after a quoted variable")
        add("AUD-98-call-env-arg", "AUD", .allow, "connect(token=os.getenv(\"TOKEN\"), retries=3)", "environment reference as an argument")
        add("AUD-99-shell-declaration", "AUD", .allow, "export PASSWORD=\"${PASSWORD}\"", "shell declaration of a variable")
        add("AUD-100-object-placeholder-comma", "AUD", .allow, "const config = { password: \"<YOUR_PASSWORD>\", retries: 3 }", "object entries after a placeholder")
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
