# Deterministic detection

This page describes `SafeEyeCore/Scanner.swift` as of the scanner false-positive
change. Everything runs locally on the pasted text. Nothing is logged or stored.

## Order of evaluation

1. **Size.** More than 1 MiB of UTF-8 returns REVIEW.
2. **Protected Secrets.** An HMAC-SHA256 match at any byte offset returns BLOCK.
   If the 100,000-window budget is exhausted the result is REVIEW, as before.
   No pattern can lower either result.
3. **Credential patterns.** Every rule is evaluated in order. The first rule
   with a non-harmless match returns BLOCK with that rule's category.
4. **Pushover user parameter without context.** REVIEW without a model context.
5. **Context and entropy.** REVIEW with a fixed context label.
6. Otherwise ALLOW.

The resulting precedence is BLOCK > REVIEW > ALLOW. A harmless match never ends
the scan. Each assignment rule checks every match. Provider rules, the
REVIEW stages and the entropy pass still run after harmless matches. The
optional model can only escalate REVIEW to BLOCK. It is not consulted for
BLOCK or for the Pushover user REVIEW.

## Provider rules (always BLOCK)

Private key headers, GitHub (`ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_`,
`github_pat_`), Anthropic `sk-ant-`, OpenAI `sk-` / `sk-proj-` /
`sk-svcacct-`, AWS `AKIA` / `ASIA`, Stripe `sk_`/`rk_` live and test, JWT,
and explicit Pushover keys. The OpenAI and Anthropic prefixes must not
follow a letter or digit, so words such as `disk-usage-…` and `task-…` no
longer match. Provider rules do not inspect the value for placeholders.

## Assignment rules

The configuration rule (`password`, `passwd`, `secret`, `token`, `api_key`,
`access_token`, `authorization`, `session_token` and similar) and the Cloudflare
rule match `key = value` or `key: value`. The value is classified as harmless only
when it is one of the following. Anything else is treated as a literal and blocks.

| Harmless form | Examples | Constraint |
| --- | --- | --- |
| Placeholder | `YOUR_API_KEY`, `your_token`, `<YOUR_PASSWORD>`, `${API_KEY}`, `$TOKEN`, `{{ password }}`, `${{ secrets.X }}`, `REPLACE_ME`, `CHANGE_ME`, `xxxxxxxx`, `***`, exact `example` / `placeholder` / `redacted` | Whole value only. No digits in `<…>`, `{{…}}` or `your_…`. `$NAME` is uppercase. Masks are 3–16 characters. |
| Null or boolean | `nil`, `null`, `None`, `undefined`, `true` | Whole value only. |
| Type annotation | `token: String`, `password: String?`, `token: Optional[str]`, `password: str` | `:` separator. A following `= …` is classified separately, so `token: String = "…"` still blocks. |
| Environment lookup | `process.env.X`, `os.getenv("X")`, `os.environ["X"]`, `System.getenv("X")`, `std::env::var("X")?`, `ENV.fetch("X")`, `ProcessInfo.processInfo.environment["X"]`, `Environment.GetEnvironmentVariable("X")` | Quoted names are uppercase snake case. A single argument. Only an empty or null fallback. `os.getenv("X", "literal")` blocks. |
| Code reference | `getPassword()`, `config.apiKey`, `try keychain.password(for: account)`, `BuildConfig.API_TOKEN` | `=` separator, spaced `=` or a declaration keyword (`let`, `const`, `val`, …). Call arguments are identifiers only. Dotted references without a call need a declaration, a `self.`/`this.`/`cls.` target or a common code root (`self`, `config`, `settings`, `os`, `process`, …). |
| Same-name parameter | `self.password = password`, `this.token = token` | Only with `self.`/`this.`/`cls.` or a declaration. `password = password` and `db.password = password` block. |

Quoted values are literals. Only a quoted value whose entire content is a
placeholder is harmless (`"<TOKEN>"`, `"${API_TOKEN}"`). `"<TOKEN> more"` blocks.
For `Authorization`, a leading `Bearer`, `Basic`, `Token` or `Digest` scheme is
removed before the placeholder check.

The value is read up to the end of the line, a top-level `;` or `,`, an unbalanced
closing bracket, an unmatched quote or a `//` / ` #` comment, for at most 512
UTF-16 units. A longer expression is treated as a literal. A comment never
suppresses another match. A credential inside it is still checked by all rules
and the entropy pass.

## Bearer rule

`Bearer <value>` blocks unless the value is a placeholder or a single prose
word: 1–15 lowercase letters, or one capital followed by lowercase letters.
For example `Bearer example` and "bearer authentication" are allowed.

## Pushover

| Input | Verdict |
| --- | --- |
| `pushover_token`, `pushover_api_token`, `pushover_user_key`, `user_key` with a 30-character value | BLOCK (Pushover) |
| `token=` or `user=` with a 30-character value and the word "pushover" anywhere in the input, e.g. `api.pushover.net` | BLOCK (Pushover) |
| `token=` with a 30-character value and no Pushover context | BLOCK (Configuration credential) |
| `user=` with a 30-character value and no Pushover context | REVIEW (Possible Pushover user key), no model |
| `user_id`, `userId` and similar names | Not a Pushover rule. Entropy rules apply. |
| A registered value | BLOCK (Protected secret) |

## Context and entropy (REVIEW)

A candidate is 20–256 characters of `[A-Za-z0-9_+/=-]`. If it starts with
`name=` and the rest is at least 20 characters, only the rest is judged.
A candidate needs Shannon entropy ≥ 3.5 bits per byte and a nearby hint word:

- Hints are whole words or camelCase parts: credential, auth, secret, token,
  password, api key, key, pushover, cloudflare, login. `keyboard`, `author` and
  `tokenizer` are not hints.
- Hex and UUID-shaped candidates (`[0-9a-fA-F-]` only) need a strong word within
  32 characters: credential, authorization, secret, token, password, pwd, api key,
  access key or private key. This covers commit hashes, checksums, trace and
  request IDs.
- Candidates made only of letters, `_` and `-` are treated as identifiers.
- `sha1-`, `sha256-`, `sha384-` and `sha512-` integrity strings are skipped.

## Known false positives (still BLOCK or REVIEW)

- A literal default or fallback, e.g. `os.getenv("X", "dev")`, blocks.
- Subscripts other than environment lookups, e.g. `credentials["password"]`, block.
- Object literals with references, e.g. `{ apiKey: config.apiKey }` (`:` separator), block.
- References with uncommon roots and no declaration, e.g. `password = vault.read`, block.
- OpenAPI or YAML structure such as `token:` followed by a nested key on the next line.
- `{{ … }}` or `${{ … }}` placeholders that contain digits.
- Prose such as "Authorization: Bearer tokens are…" still blocks.
- High-entropy non-hex values near hint words still REVIEW, e.g. a cache key.

## Known false negatives

These are accepted risks of the narrower rules. Use Protected Secrets for values
without a recognisable format.

- `password: String` (and the other listed type names) in YAML is allowed even if
  the password is literally that word.
- A dotted value with a common code root and spaces, e.g. `password = config.x`
  in an INI file, is allowed.
- `Bearer` followed by up to 15 letters without digits is allowed.
- Random letter-only values (no digits) near a hint word are not reviewed.
- Hex values with only a weak hint (auth, key, login) are not reviewed.
- Values after a top-level comma, e.g. `password = cfg.x, "literal"`, are not
  checked by the assignment rule. The entropy pass may still REVIEW them.
- A `user=` Pushover user key without context is REVIEW, not BLOCK.
- Unchanged from before: Unicode look-alike separators, zero-width characters
  inside key names, escaped or encoded values, and `SECRET_KEY=` (no matching
  key form) are not detected by assignment rules.
- With registered values and an exhausted HMAC budget, the result is REVIEW
  before provider rules run. This behaviour is unchanged and is outside this change.

## Test methodology

`Tests/FalsePositiveChecks.swift` contains 148 named scenarios, each with an
ID, group, expected verdict and rationale. Synthetic values are generated at
runtime from a fixed seed and fragments such as `"gh" + "p_"`. Failure output
names the case, expected verdict, actual verdict and category. It never prints input.
Protected cases use an in-memory `Protected` with a fixed synthetic key.
No AppKit, clipboard, Keychain or model is involved. `scripts/check.sh`
runs the corpus. `--report --tsv PATH` records verdicts without failing.

| Group | Cases | Content |
| --- | ---: | --- |
| SRC | 32 | Swift, JavaScript, TypeScript, Python, Java, Kotlin, Go, Ruby, C#, Rust declarations and references |
| DOC | 20 | Placeholders, templates, shell variables, prose |
| IDN | 17 | UUID, commit, checksum, request, trace and database IDs, CSS, integrity, logs |
| PSH | 10 | Pushover with and without context, registered value |
| POS | 26 | Provider tokens, literal assignments, REVIEW positives |
| MIX | 28 | Harmless and sensitive candidates together, bypass attempts |
| EDGE | 15 | Empty, CRLF, Unicode, NUL, zero width, long lines, size limit |

## Measured results (16 December 2026, this Mac)

macOS 27.2.1 arm64, Xcode 27.3, Swift 6.4.4, `-O`. These are synthetic corpus
results. They are not production accuracy or real-world detection rates.

| Corpus | Original scanner | This change |
| --- | ---: | ---: |
| Scenarios matching expectation | 90/148 | 148/148 |
| BLOCK → ALLOW | — | 51 |
| REVIEW → ALLOW | — | 5 |
| BLOCK → REVIEW | — | 2 (Pushover `user=` without context; review after a harmless line) |
| Expected-BLOCK cases blocked | 68/68 | 68/68 |
| Verdicts raised | — | 0 |

Two existing suites are unchanged: 125 core assertions and 19 clipboard policies.

Scan time in ms, two alternating runs of the old and new binaries. Medians from
the second run, p95 from the same run. 50 samples after 5 warmups, 15 samples
at 1000 KiB. "Source" is repeated Swift with credential-named declarations.
The old scanner stopped at its first (false) BLOCK on source, so those old
timings cover less work.

| Input | Old median / p95 | New median / p95 |
| --- | ---: | ---: |
| Prose 1 KiB | 0.119 / 0.126 | 0.130 / 0.131 |
| Prose 10 KiB | 1.129 / 1.221 | 1.227 / 1.255 |
| Prose 100 KiB | 11.127 / 11.366 | 12.085 / 12.357 |
| Prose 1000 KiB | 110.710 / 111.616 | 120.464 / 120.965 |
| Source 1 KiB | 0.042 / 0.047 (BLOCK) | 0.123 / 0.124 (ALLOW) |
| Source 10 KiB | 0.384 / 0.402 (BLOCK) | 1.220 / 1.262 (ALLOW) |
| Source 100 KiB | 3.781 / 3.877 (BLOCK) | 11.891 / 12.124 (ALLOW) |
| Source 1000 KiB | 37.716 / 38.128 (BLOCK) | 118.612 / 119.216 (ALLOW) |
| 10 KiB, 1 registered | 11.168 / 11.396 | 10.845 / 11.001 |

Prose is about 8–9% slower because of the extra Pushover context search and
assignment checks. Ordinary 10 KiB stays under the 5 ms target. The registered
case still exceeds it because of the HMAC sweep, which this change does not touch.
Reproduce with `.build/benchmark --sizes` after `sh scripts/check.sh`.
