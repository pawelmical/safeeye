# Deterministic detection

This page describes `SafeEyeCore/Scanner.swift` and `SafeEyeCore/Assignment.swift`
after the scanner false-positive change and its independent security review.
Everything runs locally on the pasted text. Nothing is logged or stored.

## Order of evaluation

1. **Size.** More than 1 MiB of UTF-8 returns REVIEW.
2. **Protected Secrets.** An HMAC-SHA256 match at any byte offset returns BLOCK.
   If the 100,000-window budget is exhausted the result is REVIEW, as before.
   No pattern can lower either result.
3. **Credential patterns.** Every rule checks every match in order. The first
   rule with a literal match returns BLOCK with that rule's category. Ambiguous
   matches are remembered and do not stop the scan.
4. **Ambiguous assignment or bearer value.** REVIEW (method "Ambiguous value").
5. **Pushover user parameter without context.** REVIEW.
6. **Context and entropy.** REVIEW with a fixed context label.
7. Otherwise ALLOW.

The resulting precedence is BLOCK > REVIEW > ALLOW. A harmless or ambiguous match
never ends the scan and never hides another match. Stages 4 and 5 carry no model
context, so the optional on-device model is never consulted for them. The model
can only escalate stage 6 REVIEW to BLOCK.

## Provider rules (always BLOCK)

Private key headers, GitHub (`ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_`,
`github_pat_`), Anthropic `sk-ant-`, OpenAI `sk-` / `sk-proj-` / `sk-svcacct-` /
`sk-admin-`, AWS `AKIA` / `ASIA`, Stripe `sk_`/`rk_` live and test, JWT and
explicit Pushover keys. Provider rules never check for placeholders.

- `sk-` and `sk-ant-` may follow anything except a letter. Digits and
  percent-encoded separators such as `%20` or `%3D` are accepted. Words such as
  `disk-usage-…` and `risk-…` do not match.
- Distinctive prefixes (`sk-ant-`, `sk-proj-`, `sk-svcacct-`, `sk-admin-`)
  also match right after letters when the value looks generated: it mixes upper
  case, lower case and digits, or contains a run of at least 16 characters between
  `-`/`_` that mixes letters and digits. `abcsk-proj-<key>` and
  `abcsk-proj-ab3ab3…` block. `task-proj-management-dashboard-v2` does not.
- Scanner inputs are not normalized. Clipboard inspection also supplies
  decoded text from supported rich formats and once-decoded HTTP(S) links.
  URL user information blocks. A nonempty credential-shaped URL parameter
  requires at least review, even when too short for an assignment pattern.

## Assignment rules

The configuration rule (`password`, `passwd`, `secret`, `token`, `api_key`,
`access_token`, `authorization`, `session_token` and similar) and the Cloudflare
rule match `key = value` or `key: value`. `Assignment.classify` returns one of:

- **harmless.** The value resembles code or a placeholder. This match is skipped.
- **ambiguous.** The value could be code or configuration. Result is REVIEW
  unless something else blocks.
- **literal.** Any value not positively recognised. Result is BLOCK.

An unquoted, spaced colon label outside a structured value can introduce a
short instruction such as `Password: use a password manager.`. Only a bounded
vocabulary of complete phrases qualifies. Additional words, quoted strings
and equals assignments do not get this exception. Object members such as
`{ apiKey: config.apiKey }` can refer to a matching code symbol. Literal
credentials that happen to match these forms may be missed. Other rules and
exact registered matches remain active.

### Placeholders

| Form | Class | Notes |
| --- | --- | --- |
| `<YOUR_PASSWORD>`, `<TOKEN>`, `<your-api-key>`, `<github_token>` | harmless | Optional `your`, an optional word, then a credential noun such as token, password, secret, key, api key or credentials. `<Blue.Cactus>` is a literal. |
| `YOUR_API_KEY`, `YOUR_PASSWORD_HERE`, `your_stripe_api_key`, `your-api-key-here` | harmless | One separator style, an optional word, then a credential noun. `YOUR_RANDOM-PASSPHRASE` and `your-private-passphrase` are literals. |
| `REPLACE_ME`, `REPLACE_WITH_YOUR_PASSWORD`, masks `xxx`–16 × `x`, `***`, `...`, exact `example`, `placeholder`, `redacted` | harmless | Whole value only. |
| `{{ password }}`, `{{ .Values.token }}`, `${{ secrets.GITHUB_TOKEN }}` | harmless | No digits. |
| `${NAME}`, `$NAME` unquoted or in double quotes | harmless | `$NAME` is uppercase without digits. `$TEST987654` is a literal. |
| `'${NAME}'`, `'$NAME'` in single quotes | ambiguous | Shells and SQL do not interpolate single quotes. Some formats do. |
| `changeme`, `CHANGE_ME`, `replace_me`, `changeit` | ambiguous | Common default passwords. |

Quoted values are literals unless the entire quoted content is a placeholder.
For `Authorization`, a leading `Bearer`, `Basic`, `Token` or `Digest` scheme is
removed before the placeholder check.

### Source-code evidence

Code evidence must be local to the line. Any one of these counts:

- a declaration keyword starting the statement (after the last `;`, `{` or `}`)
  and ending right before the key, e.g. `let`, `var`, `const`, `val`, `auto`,
  `String` or `private let`. Prose such as `my private password = …` and
  earlier statements such as `// private key setup; password = …` do not count;
- a `self.`, `this.` or `cls.` target starting the statement;
- an open parenthesis before the key (a parameter list).

Whitespace around `=` is not code evidence.

| Value | Class |
| --- | --- |
| `nil`, `null`, `None`, `undefined`, `true`, `false` | harmless |
| Environment lookup: `process.env.X`, `os.getenv("X")`, `os.environ["X"]`, `System.getenv("X")`, `std::env::var("X")?`, `ENV.fetch("X")`, `ProcessInfo.processInfo.environment["X"]`, `Environment.GetEnvironmentVariable("X")` | harmless. Quoted names are uppercase snake case, with one argument and only an empty or null fallback. |
| `: Type` annotation (`String`, `str`, `Optional[str]`, …) with code evidence, a structural type (`?`, `[]`, `<>`, `\|`), or a trailing `;` | harmless. `token: String = …` classifies the default separately. |
| `: Type` annotation without that evidence, e.g. YAML `password: String` | ambiguous |
| Reference or call with identifier arguments (`config.apiKey`, `getPassword()`, `try keychain.password(for: account)`) and code evidence | harmless |
| Reference whose final symbol mirrors the key: lowerCamel or UPPER_SNAKE ending with it (`settings.DB_PASSWORD`, `getPassword()`) | harmless |
| Reference without evidence, spaced `=` (`password = app.Synthetic123`, `password = Winter(Summer)`) | ambiguous |
| Reference without evidence, unspaced `=` (`password=app.Synthetic123`) | literal |
| Same name as the key (`self.password = password`) | harmless with declaration or member evidence, otherwise literal |
| Anything else, including calls with literal arguments | literal |

### Value extent

Trailing text is discarded only after positive evidence of a syntactic
boundary. Without it the text stays in the value, and a harmless prefix such as
`nil`, `example` or `"$TEST"` cannot hide it.

A quoted value ends at its closing quote on the same line. If there is no
closing quote, or text is joined to the closing quote (`"$TEST"Secret`,
`"$X".Secret`), it is a literal.

A comma right after a closing quote is part of a shell word: `PASSWORD="example",Secret`
assigns `example,Secret`. The comma separates only with context: code evidence or
structure (a quoted key, an open `{`/`[`), and a new entry after it, or nothing at all
after it. So `{"token": "${TOKEN}", "retries": 3}`, `{"password":"example","retries":3}`
and `connect(password="${PASSWORD}", retries=3)` are harmless. `"$TEST",Secret`,
`"${TEST}",Secret`, `"example",12345678` and `f(password="${X}",Secret)` are literals.
A spaced comma without context (`PASSWORD="example", Secret`) is ambiguous (REVIEW).
The same rule applies after the closing quote of an enclosing string.

An unquoted value is read for at most 512 UTF-16
units, otherwise it is a literal. It ends at:

- the end of the line or a ` #` comment;
- a `)`, `]` or `}` whose opener precedes the key on the same line, followed by
  the end of input, whitespace, `,`, `;`, `.` or further closers.
  `connect(password=nil)` and `{"password": null}` end there.
  `password=nil)Secret`, `password=null]Secret` and `connect(password=nil)Secret`
  are one literal;
- the closing quote of a string that encloses the key, e.g. `-H "Authorization: …"`,
  under the same follow rule except `.`, with the comma rule above;
- `;` or `,` followed only by whitespace, or with code evidence (`,` also after a
  quoted key or inside `{`/`[`) when a new entry follows: a quote, the end of the
  line, a closer, or a name followed by `=` or `:` (up to four words, e.g.
  `let retries =`). `{"password": null, Secret}` and `password=nil;Secret` are
  each one literal;
- `//` with code evidence.

A comment or later text never suppresses another match. All rules and the entropy
pass still check it.

## Bearer rule

`Bearer <value>` outside an Authorization assignment:

- harmless for a placeholder (`Bearer example`) or a prose term such as
  "token", "tokens", "authentication" or "scheme";
- ambiguous for any other 1–15 letter word, including inside a sentence
  (`Bearer syntheticpass`, `Bearer syntheticpass for testing`);
- a literal otherwise.

`Authorization: Bearer syntheticpass` is still a literal through the assignment rule.

## Pushover

| Input | Verdict |
| --- | --- |
| `pushover_token`, `pushover_api_token`, `pushover_user_key`, `user_key` with a 30-character value | BLOCK (Pushover) |
| `token=` or `user=` with a 30-character value and the word "pushover" anywhere in the input | BLOCK (Pushover) |
| `token=` with a 30-character value and no Pushover context | BLOCK (Configuration credential) |
| `user=` with a 30-character value and no Pushover context | REVIEW (Possible Pushover user key), no model |
| `user_id`, `userId` and similar names | Not a Pushover rule. Entropy rules apply. |
| A registered value | BLOCK (Protected secret) |

## Context and entropy (REVIEW only)

A candidate is 20–256 characters of `[A-Za-z0-9_+/=-]`. If it starts with
`name=` and the rest is at least 20 characters, only the rest is judged.
A candidate needs Shannon entropy ≥ 3.5 bits per byte and a nearby hint word.
Entropy never produces BLOCK.

- Hints are whole words or camelCase parts: credential, auth, secret, token,
  password, api key, key, pushover, cloudflare, login.
- Hex/UUID candidates and letter-only candidates need a strong word within 32
  characters: credential, authorization, secret, token, password, pwd, api key,
  access key or private key.
- Letter-only candidates are code identifiers unless their case changes like
  random text, averaging under three letters per camelCase word.
  `AbCdEfGh…` after "API key is" is REVIEW. `refreshAuthenticationToken…` is not.
- `sha1-`, `sha256-`, `sha384-` and `sha512-` integrity strings are skipped.

## Known false positives (BLOCK or REVIEW)

- Literal env defaults (`os.getenv("X", "dev")`) and non-env subscripts
  (`credentials["password"]`) block.
- `{ apiKey: config.apiKey }` blocks because `:` references are YAML-like literals.
- Python or INI-like `password = vault.read()` without code evidence or a mirrored
  name is REVIEW. TypeScript class fields with only `private` are REVIEW.
- YAML `password: String` is REVIEW. `changeme` and single-quoted variables are REVIEW.
- A short `Bearer word` is REVIEW unless the word is a prose term, also inside sentences.
- `{{ … }}` placeholders with digits, "Authorization: Bearer tokens are…", and
  OpenAPI `token:` followed by a nested key still block.

## Known false negatives

These are accepted risks. Use Protected Secrets for values without a recognisable format.

- Placeholder-vocabulary values such as `your-private-key`, `<Blue_Token>` or
  `YOUR_RANDOM_PASSWORD` are allowed.
- A mirrored symbol such as `password = Corp.PASSWORD` or `password = x.dbPassword`
  is allowed.
- Booleans, null and full env-lookup expressions are allowed in any file type,
  e.g. `password=true`, `password=process.env.X`.
- After a positive boundary, later text is not part of the value, e.g.
  `connect(password=nil), Secret` or `let password = nil; retries = Secret`.
  Other rules and the entropy pass still check that text.
- Letter-only values in a single case near hint words are not reviewed.
- Hex values with only a weak hint (auth, key, login) are not reviewed.
- A `user=` Pushover user key without context is REVIEW, not BLOCK.
- Unchanged from before: Unicode look-alike separators, zero-width characters
  in key names, escaped or encoded values, `SECRET_KEY=` (no matching key
  form), and the REVIEW returned before provider rules when the HMAC budget is
  exhausted.

## Test methodology

`Tests/FalsePositiveChecks.swift` contains 248 named scenarios. Each has an ID,
group, expected verdict and rationale. Synthetic values are generated at runtime
from a fixed seed and fragments such as `"gh" + "p_"`. Failure output names the
case and both verdicts but never prints input. Protected cases use an in-memory
`Protected` with a fixed synthetic key. No AppKit, clipboard, Keychain or model
is involved. `scripts/check.sh` runs the corpus. `--report --tsv PATH` records
verdicts without failing.

| Group | Cases | Content |
| --- | ---: | --- |
| SRC | 32 | Swift, JavaScript, TypeScript, Python, Java, Kotlin, Go, Ruby, C#, Rust declarations and references |
| DOC | 20 | Placeholders, templates, shell variables, prose |
| IDN | 17 | UUID, commit, checksum, request, trace and database IDs, CSS, integrity, logs |
| PSH | 10 | Pushover with and without context, registered value |
| POS | 26 | Provider tokens, literal assignments, REVIEW positives |
| MIX | 28 | Harmless and sensitive candidates together, bypass attempts |
| EDGE | 15 | Empty, CRLF, Unicode, NUL, zero width, long lines, size limit |
| AUD | 100 | Independent review findings as pairs (three rounds): spaced and unspaced, quoted and unquoted, declarations and prose, placeholders and plausible passwords, provider boundaries, strong and weak entropy context, bearer, registered overrides, mixed inputs, harmless prefixes followed by text after unmatched closers or quotes, commas joined after closing quotes, and the matching ALLOW controls |

One expectation change is explicit. MIX-23 (`db.password = Correct.Horse`), MIX-24
(`password = Correct.Horse`) and MIX-28 (`my password = Correct.Horse`) moved from
BLOCK to REVIEW. The review asked for REVIEW when a spaced reference-shaped value
lacks code evidence. None of them is ALLOW.

## Measured results (16 December 2026, this Mac)

macOS 27.2.1 arm64, Xcode 27.3, Swift 6.4.4, `-O`. These are synthetic results.
They are not production accuracy or real-world detection rates.

| Corpus (248) | 64f593f original | 209909c first PR | 8b4612b second round | 8f1a39a third round | Current |
| --- | ---: | ---: | ---: | ---: | ---: |
| Scenarios matching expectation | 140 | — | — | 242 | 248 |
| Expected-BLOCK cases blocked | 114/114 | — | — | 109/114 | 114/114 |

Rounds not rerun on the 248-scenario corpus are marked —. On the earlier 235-scenario
corpus they matched 187 (209909c) and 221 (8b4612b).

Against `8b4612b`, 14 verdicts changed: 13 ALLOW → BLOCK (premature value
termination and the embedded `sk-proj-` run) and `Bearer syntheticpass for testing`
ALLOW → REVIEW. No other verdict changed, including all ALLOW controls.

Against `8f1a39a`, 6 verdicts changed: five commas joined after a closing quote
ALLOW → BLOCK and the spaced comma without context ALLOW → REVIEW. The 7 ALLOW
controls of that round (JSON, compact JSON, keyword arguments, env reference
arguments, shell declarations, object literals, trailing comma) are unchanged.

An independent 47-case review harness compared the same three versions.
Against `64f593f`, the current scanner returns ALLOW for 4 cases that were
BLOCK or REVIEW: `password=true`, `password=process.env.SYNTHETIC`,
`let token: String` and a UUID after "login". It returns REVIEW instead of BLOCK
for 10 cases: 9 ambiguous values and the Pushover `user=` parameter. All other cases are identical to `64f593f`.
The third round left all 47 independent verdicts unchanged.

Scan time in ms, two alternating rounds of all three binaries, second-round
median and p95. 50 samples after 5 warmups, 15 samples at 1000 KiB. "Source" is
repeated Swift with credential-named declarations. The original scanner stopped
at its first (false) BLOCK on source.

| Input | 64f593f | 209909c | Current |
| --- | ---: | ---: | ---: |
| Prose 1 KiB | 0.118 / 0.119 | 0.125 / 0.128 | 0.138 / 0.143 |
| Prose 10 KiB | 1.126 / 1.146 | 1.217 / 1.241 | 1.328 / 1.355 |
| Prose 100 KiB | 11.203 / 11.368 | 11.980 / 12.111 | 13.180 / 13.344 |
| Prose 1000 KiB | 110.027 / 111.335 | 119.641 / 120.639 | 131.402 / 132.876 |
| Source 10 KiB | 0.384 / 0.392 (BLOCK) | 1.194 / 1.228 | 1.291 / 1.312 |
| Source 1000 KiB | 37.092 / 37.461 (BLOCK) | 118.085 / 120.319 | 127.484 / 128.005 |
| 10 KiB, 1 registered | 10.788 / 11.047 | 10.971 / 11.600 | 11.056 / 11.282 |

Prose is about 18% slower than the original, mainly because of the embedded-provider
pass and the Pushover context search. Ordinary 10 KiB stays under the 5 ms target. The
registered case still exceeds it because of the HMAC sweep, which is unchanged.
Bounded pathological inputs (nested calls, unbalanced quotes and brackets at the
512-unit bound) took under 1 ms. About 1 MB of repeated assignments, bearer
words or `disk-` words took 52–214 ms. Reproduce with `.build/benchmark --sizes`
after `sh scripts/check.sh`.
