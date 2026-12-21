# Everyday paste recovery · 21 December 2026

Stage A passed with 501 scanner scenarios, 369 everyday cases and 36
transaction scenarios. A matching single-quoted HTML link previously
required review. An unverifiable URL with unsupported HTML previously
qualified for automatic plain replacement. The new cases check both
decisions, including a private native pasteboard for the URL. The
destination suite passed 20 consecutive runs with injected focus changes.
Both targets built and passed strict signature verification in Debug and Release.

The local Debug receiver confirmed 100/100 mixed edits, then a synthetic
credential was held and Cancel pressed via AXPress with no edit for 22 s,
then another 100/100 mixed edits. No unexpected or duplicate edits.
Median/p95 acknowledgment times were 31.40/38.16 and 31.54/43.08 ms.
An earlier unprotected control timed out and its repeat delivered.
Earlier interrupted runs lost focus or clipboard stability, or never armed.
These results describe uninterrupted directed shortcuts only.

A signed probe using DestinationWatch verified the field before and after
a simulated click refresh twice each in ChatGPT and Claude. One initial
attempt lost activation. Empty composers could not be confirmed, so no
chat text was entered. The 20 ordinary chat fixtures passed in memory.
Physical rapid clicks, 20 edits per client and live cross-field rejection
remain unverified.

# ChatGPT focus recovery · 21 December 2026

On ChatGPT 26.1215.41732 (`com.openai.codex`), a signed diagnostic using
the production destination watcher attached successfully. The focused
window was available but the focused element returned AXError.noValue.
The manual accessibility attribute was unsupported. With enhanced UI off,
the original watcher had no cached field in 12 checks spaced 400 ms apart.

The enhanced UI setter returned -25208 even though the next read showed
the flag enabled. Restoring it to false reproduced the missing field.
In two recovery runs starting with the flag off, the updated watcher
first showed a cached field at the 2.4 s check and confirmed the same
window and field at 4.8 s. These were running-process focus checks only.
Physical paste delivery and secret suppression in ChatGPT remain unverified.

Stage A passed, including 501 scanner scenarios and 345 everyday cases.
Both targets built and passed strict signature checks in Debug and Release.
In the separate AppKit receiver a synthetic credential arrived without
protection. With the receiver-only Debug guard, the warning was held and
Cancel was selected via AXPress, with no edit for 22 seconds. The mixed
series confirmed 100/100 ordinary edits and zero unexpected or duplicate
edits (directed shortcuts, median 47.38 ms and p95 49.47 ms to acknowledgment).

# Formatting and plain text fallback · 18 December 2026

On 69e1812 all five new matching color examples required review. The
new run passed 278 everyday cases, 248 scanner cases, 36 transaction
scenarios and the full Stage A script. Both targets built in Debug and
Release and passed strict signature verification.

The receiver-only Debug guard used the optional fallback. A selection with
an unsupported CSS class changed generation and delivered one ordinary edit
without pressing a button. The guard reported a plain text request. Private
pasteboard checks verified exact UTF-8 output, refusal after a clipboard
change and single-use authorization. The mixed batch confirmed 100/100
edits including 14 dark style fixtures, with no duplicates or unexpected
edits. Driver acknowledgment latency was 45.91 ms median and 53.53 ms p95.

An unprotected list credential arrived in the negative control. Under
protection, a credential with an unsupported class was held. AXPress on
Cancel left the receiver unchanged for 22 seconds. A separate list
credential reached the receiver once after Continue Once. These are
directed AppKit tests. Physical pasting in Claude remains unverified.

# Chromium paragraphs and lists · 18 December 2026

The expanded everyday suite moved from 253/258 on 6f560e6 to 258/258.
After replacing a test precondition trap with an explicit failure count,
the baseline also failed the paired metadata and source credential cases.
Stage A passed after the change, including 248 scanner cases. Debug and
Release built and passed strict signature verification for both targets.

An in-memory inspection of a Claude paragraph selection returned allow
with an empty registration set and AI off. No chat client received test
input. This does not measure end-to-end delivery in Claude.

The Debug guard was scoped to the sibling AppKit receiver. The directed
driver confirmed 100/100 mixed field edits including 16 Chromium lists,
zero duplicates and zero unexpected edits. Driver latency to acknowledgment
was 38.50 ms median and 48.72 ms p95. The test uses synthetic shortcuts.
The list credential control delivered once without receiver protection.
With protection, AXPress on Cancel left the receiver unchanged for 22 s.
Continue Once produced one credential edit in a separate run.

# Equivalent clipboard text · 18 December 2026

The expanded everyday suite passed 244/249 cases on 60f0d90 and 249/249
after the change. Four benign inputs moved from review to allow. One
divergent HTML case still required review and lost its plain-copy shortcut.
An isolated native pasteboard confirmed that an empty smart paste hint
with matching styled text passed inspection and a populated hint did not.
The first fixture incorrectly used a legacy type as a UTI. The corrected
fixture declares it through AppKit and reads the resulting item types.

Stage A checks passed. Both targets built in Debug and Release and passed
strict signature verification. These results cover clipboard inspection,
not end-to-end delivery in a chat client. The original warning category
was unavailable, so its specific trigger remains unknown.

# Warning continuation · 17 December 2026

Local changes on 49b3336. The Debug driver pressed real warning buttons
with AXPress and checked the independent receiver's edit counters. A
directed shortcut and AXPress do not establish physical mouse or keyboard
behavior in other apps. The existing Release stayed running with its
normal scope. The additional Debug guard was scoped to the receiver.

| Attempts | Observation |
|---|---|
| 1–4 | One focus or clipboard change, two unavailable targets, one failed warning lookup. The driver now checks both button title and description. |
| 5–6 | Before production changes, Continue Once and Continue as Plain Text each resulted in one expected edit. |
| 7 | With a flagged UTF-8 fixture and opaque extra type the old guard held the paste. The driver found the destination and panel but no sensitive text action. |
| 8–10 | After the fix, Paste Sensitive Text Once, Continue Once and Continue as Plain Text each had one hold, one button decision, one request and one expected edit. No other or duplicate edits at acknowledgment. |
| 11–13 | Two interruptions before posting. Cancel then recorded an explicit cancellation, no replay and unchanged receiver counters and generation for 22 seconds. |
| 14–22 | After UTF-16 hardening and activation feedback, two pre-post changes, four unarmed receivers, one unavailable target, one failed destination check and one interrupted mixed series after three requests. Two replay requests were recorded in that series. No successful final live rerun. |

The new restricted-extraction checks exposed an odd-length UTF-16
alternative that could still permit original replay. Explicit length
validation fixed that failure. The full Stage A script passed, including
the new panel checks, 237 everyday cases, 248 scanner cases and 33
transaction scenarios. Both apps built and passed strict signature
verification in Debug and Release. Manual testing in real clients and a
stable final receiver run remain open. No confirmed cause for a failed
physical click in the user's client.

# Everyday pasting · 17 December 2026

Local working tree based on 09c2a47, macOS 27.2.1 arm64, Xcode 27.3,
Swift 6 language mode. **Manual verification still required before merge.**
No live client drafts were inspected or sent.

## What changed

The original scanner passed its existing 248 cases. The new, deliberately
failure-oriented clipboard corpus initially matched 80 of 220 expectations.
The first representation changes matched 190. In six unsupported HTML
cases the expected review was retained and the expected action was corrected
to permit explicit extraction of the independently checked plain text.
The prose and code changes brought this set to 220. Additional cases exposed
three unnecessary reviews of UTF-8 fragments and three automatic approvals
of short or boolean-like credential parameters. The final corpus matched
237/237, plus a separate registered fingerprint in raw markup. This corpus
does not estimate the frequency of false alarms in everyday use.

The full Stage A script passed in the desktop session, including 125 core
assertions, 248 scanner cases, 121 delivery-accounting sequences, 33 policy
scenarios, private AppKit pasteboard checks and five receiver layouts.
The first restricted run hit a stale module cache with two path casings.
The scripts now use a separate cache. A restricted private pasteboard
write and restricted signing attempt failed. Both worked in the desktop
session. Both targets built in Debug and Release with Apple Development
and passed strict signature verification. Xcode skipped App Intents metadata.

## Directed Debug runs

Each mixed series cycled through five formats, 20 times each. The driver
checked receiver counters after edits, including the final count. Each series
had 100 guard requests, 200 process shortcuts including replays, 100 edits in
field A and zero secret, other or duplicate deliveries. No missing edits or
timeouts occurred in the three series. Initial AX readiness was transient.

| Run | Confirmed | Driver acknowledgment median / p95, ms |
|---|---:|---:|
| Initial | 100/100 | 39.90 / 49.65 |
| After additional URL and fragment checks | 100/100 | 32.41 / 49.92 |
| After bounded receiver readiness check | 100/100 | 46.60 / 49.47 |

Final run median / p95 in ms, using Debug instrumentation. Callback batches
were 0.5965 / 2.7927 and 0.5988 / 2.5281. Clipboard capture was 0.6665 /
0.8823, destination verification 0.6096 / 0.7507, validation 0.7312 /
3.4294 and shortcut to replay request 3.5246 / 6.2816. Acknowledgment includes
AX observation. These measurements do not measure physical keyboard latency.
The separate optimized 10 KiB scanner benchmark measured 1.353 / 1.604 ms
without registrations and 11.278 / 11.715 ms with one registered secret.

Two negative controls confirmed one synthetic secret edit each with the
guard absent. One other control stopped before sending due to focus or
clipboard drift. Of six protected hold attempts, one stopped before sending,
two could not confirm arming, one lost observation after other input, and
two saw unchanged counters for 22 seconds with a recorded hold. One of
these two cancelled on other input. The final one expired by timeout with
no replay. The interrupted observation is inconclusive.

Two UI-directed shortcuts were cancelled during destination verification.
One plain continuation trial lost focus and another timed out after other
input. A conflicting process prevented an additional launch. A Continue Once
trial could not verify the receiver. The transaction and private pasteboard
tests cover replacement, drift, expiry and single use. **No confirmed
end-to-end button delivery** for Continue as Plain Text or Continue Once,
and no confirmed explicit Cancel click. Physical shortcuts and compatibility
with ChatGPT, Claude and Codex on this build remain untested. Follow
[Verification](Verification.md) before merging.

# Stage A · 15–16 December 2026

**NO-GO for declaring Stage A verified.** A process-directed test passed.
The operator subsequently reported blocked pastes in both Claude and
ChatGPT on this Mac. This is manual feedback. The app versions, exact
fixture, control deliveries and response to each action were not recorded.
It does not establish support across clients or versions.

## Clipboard recovery · 16 December 2026

The operator confirmed the ordinary fixture pasted without a warning in
both ChatGPT and Claude on the updated Release. Cancel and Allow once in
these clients remain unverified.

Two restricted runs trapped at the first private pasteboard write. The
same optimized binary passed in the desktop session. The revised test
reports the failed operation and exits 1 in the restricted runner. The
full Stage A script passed in the desktop session, including native checks.

The approved ordinary fixture had UTF-8, BOM-prefixed external UTF-16 and
Cocoa RTF with a ligature attribute. Both plain values matched. The old
code returned REVIEW with replay available for any RTF. The same fixture
returned ALLOW after the fix. This example did not reproduce the disabled
replay button. An unknown extra type on a private pasteboard reproduced
that separate failure mode.

On 950bfa8, Stage A checks passed, including 248 scanner cases, the
existing 19 clipboard cases and new tests for Cocoa-generated RTF, Unicode,
divergent and malformed formats, hidden fields, a split credential, privacy
markers, explicit plain copy, a second scan and stale clipboard rejection.
The private pasteboard test preserved the replacement text when a stale
copy was attempted. Debug and Release built and passed strict signature
checks for both targets. The 100-delivery run below predates these changes.

## Destination recovery · 16 December 2026

On macOS 27.2.1 arm64, signed probes could attach AX observers to both
clients but initially received AXError.noValue for the focused UI element.
Both later exposed AXTextArea with a matching window. The probes requested
manual Electron accessibility in Claude. ChatGPT rejected a separate
AXEnhancedUserInterface request. That request is absent from the product.
The exact trigger for the original missing field remains unconfirmed.

Two regressions were reproduced in isolation. One temporary missing sample
left the old watch empty after a single attempt. A failed verification
left an obsolete cached field available on the following shortcut.
Both checks now pass, including reset, supersession and reentrant invalidation.

On ceb57c2, a temporary signed diagnostic switched between Claude 19.9903.1
and ChatGPT 26.1212.21740 twice each. All 20 checks matched the cached
window and field (0.1, 0.5, 1.2, 2.4 and 4.4 seconds after activation).
These were warmed processes. No client delivery or cold-start result is
inferred from focus checks.

The separate signed Debug receiver confirmed 100/100 directed ordinary
edits, zero unexpected edits, duplicates, secrets or timeouts. Guard metrics
recorded 100 requests and 200 process shortcuts. Driver median/p95 was
46.06/49.79 ms including acknowledgment, guard request 4.09/7.59 ms.
One synthetic hold produced a guard hold and 22 seconds with no receiver
change. Activation changed during observation, so decision timeout remains
unverified. Stage A checks and both signed configurations passed.

## Third independent review of PR #1 · 16 December 2026

A comma after a closing quote was an unconditional boundary, so
`PASSWORD="example",Secret`, `"$TEST",Secret` and `"${TEST}",Secret` were ALLOW on
8f1a39a (baseline BLOCK). The comma now separates only with code or structural context
and a following entry, or with nothing after it. A spaced comma without context is
REVIEW. 13 AUD scenarios were added: 6 failing reproductions and 7 ALLOW controls. The
248-scenario corpus matches 140, 242 and 248 expectations for 64f593f, 8f1a39a and the
current scanner. All 114 expected-BLOCK cases block. Only the 6 intended verdicts
changed. The 47-case independent harness is unchanged. Stage A passed. Debug and Release
built and verified for both targets. The prose 10 KiB median is 1.358 ms, the same as
8f1a39a.

## Second independent review of PR #1 · 16 December 2026

Seven further BLOCK → ALLOW regressions on 8b4612b were reproduced and fixed.
A harmless prefix followed by text after an unmatched `)`, `]`, `}` or a closing quote
no longer hides that text. `Bearer syntheticpass for testing` is REVIEW. A
distinctive `sk-proj-` prefix with a long letter-digit run blocks after letters. The
value extent now needs positive evidence of a syntactic boundary. 24 AUD scenarios
were added: 14 reproduce regressions, 10 are ALLOW controls. The 235-scenario corpus
matches 135, 187, 221 and 235 expectations for 64f593f, 209909c, 8b4612b
and the current scanner. All 109 expected-BLOCK cases block. Only the 14 intended
verdicts changed against 8b4612b. The 47-case independent harness is unchanged. Stage A
passed. Debug and Release built and verified for both targets. The prose 10 KiB median
is 1.333 ms, the same as 8b4612b. See [Detection](Detection.md).

## Independent security review of PR #1 · 16 December 2026

A 47-case independent harness reproduced exactly against 64f593f and 209909c.
29 verdicts were weaker than the original. 24 were accepted and fixed in
SafeEyeCore/Assignment.swift and the provider rules. Five were rejected
with justification: `password=true`, `password=process.env.X`,
`let token: String`, a UUID after "login", and `user=` without Pushover
context as REVIEW. The current scanner has no automatic ALLOW for any
accepted finding. 13 are BLOCK, 2 entropy cases are REVIEW as originally, and 9 ambiguous cases are REVIEW. 63 paired AUD scenarios
were added. The 211-scenario corpus matches 122, 176 and 211 expectations for
64f593f, 209909c and the current scanner. All 96 expected-BLOCK cases block.
MIX-23, MIX-24 and MIX-28 changed from BLOCK to REVIEW explicitly. All other
suites passed. Debug and Release built and verified for both targets.
Prose scanning is about 18% slower than 64f593f. The 10 KiB median is 1.328 ms.
See [Detection](Detection.md).

## Scanner false positives on 64f593f · 16 December 2026

Branch fix/scanner-false-positives. Only deterministic scanning changed.
Baseline `sh scripts/check-stage-a.sh` passed, and Debug and Release built
for both targets with strict codesign verification. A new 148-scenario
synthetic corpus matched 90 expectations against the original scanner.
All 68 expected-BLOCK cases were blocked. The mismatches were source
declarations, environment lookups, placeholders, hex identifiers near
"auth", "key" or "login", a `disk-…` identifier matched as OpenAI, and
`user=` treated as Pushover without context. After the change 148/148
match: 51 BLOCK→ALLOW, 5 REVIEW→ALLOW and 2 BLOCK→REVIEW. No verdict was
raised. The 125 core assertions and other suites passed unchanged. Debug
and Release rebuilt and verified. Optimized prose scanning is about 8–9%
slower, with a 10 KiB median of 1.227 ms against 1.129 ms. See [Detection](Detection.md)
for rules, limitations and timings. These are synthetic results only.

## Personal-use follow-up on 32b2525

The menu now distinguishes paused, unavailable, outside selection, unknown
field and ready. Five status checks and bounded AX startup recovery checks
passed. A fresh launch previously stalled at an unverified destination.
Debug diagnostics later recorded recovery to a ready field after initial
failure. The observer still invalidates work immediately on a focus change.

The first transient notice crashed Debug in NSHostingView layout after
rejecting an unverified destination. The next synthetic secret reached
the receiver without consent. After switching that notice to fixed AppKit
labels, three unverified ordinary attempts were dropped and the process
remained alive. A background secret attempt was also dropped. The same
guard PID subsequently handled 100 directed ordinary requests with 200
callbacks and 100 confirmed edits, zero secret, duplicate or other edits.
Driver median was 36.94 ms and p95 was 48.71 ms. These are Debug timings.

The separate hold test did not establish decision timeout. Three attempts
showed a hold followed by other input and an interrupted observation. One
additional run never armed. The last receiver reported zero secrets,
four unexpected changes and zero duplicates. No further focus automation
was attempted. Physical Command-V in the independent receiver still needs
a recorded end-to-end sequence.

Signed Debug and Release compiled. The normal Release process was launched
without test arguments. The full regression script passed. The final 10 KiB
scan median/p95 was 1.363/2.357 ms without registration and 10.779/10.977 ms
with one registration. No inference or matching rules changed.

## A0 and provenance

Working directory /Users/pawelmical/Projects/SafeEye, main. The initial
inspection reported an unborn HEAD with 28 untracked entries. On resumption
HEAD was e188375. The working tree includes new files outside git diff.
No commits or signing configuration changes were made by the implementation.
macOS 27.2.1, arm64, Xcode 27.3, SDK 27.3, Swift 6.4.4, deployment 26.0.
One initial SafeEye instance (7160), pause off, default scope com.openai.chat,
com.openai.codex, com.anthropic.claudefordesktop, AI off. The signed diagnostic
started its child after AX and posting preflights. The old global HID automation
was excluded because it could not bind the synthetic shortcut to the receiver.
The isolated Pushover rule blocked. Baseline Debug and Release passed strict
Apple Development verification. Both had identifier pl.safeeye.probe.

## Changes and evidence

- A1 replaced the in-process probe and its custom response path with the
  SafeEyeReceiver target (pl.safeeye.receiver), two windows, NSTextField
  and rich NSTextView. No scanner dependency. An initial paused delivery
  and an A7 paused delivery each produced exactly one synthetic secret.
- A2 replaced fixed product labels with discovered application metadata.
  Workspace lookup alone missed the installed ChatGPT. The final catalog
  resolves /Applications/ChatGPT.app as com.openai.codex on this machine.
  Unresolved IDs, missing metadata, duplicates and rename checks passed.
- A3 private NSPasteboard integration with safe plain and synthetic Pushover
  HTML in one item returned allow through the original plain-only reader
  and block through the new snapshot. Changed generation was rejected.
- A4 the old predicate accepted the same valid ticket twice. This did not
  demonstrate two deliveries. The new state machine enforces transitions and
  consumes the replay permission once. Tests initially could not compile
  against the missing APIs. 28 named routing and transaction cases now pass.
- A5 pre-cancelled work invoked the injected classifier before the fix.
  Final test recorded zero calls. A blocked count requires a denied detection.
  The health timer checks access and tap state only. Lifecycle notifications
  invalidate work. Actual OS revocation, disablement, lock and sleep are untested.
- A6 and A7 Debug and Release for both targets built and passed codesign
  --verify --strict under Apple Development. SafeEye designated requirements
  matched. The core suite passed 125 assertions and 121 accounting sequences
  at baseline and on the final run. These are logic results. Final checks
  also include 19 clipboard cases plus drift, AX roles, outcome accounting,
  application catalog, private pasteboard and fixture replacement. Source
  checks found three reviewed stdout sites for Debug status, timings and
  driver results. This does not constitute a runtime OS log audit.

## Native delivery and attempts

Only fabricated samples. The test scope temporarily selected the receiver.
Shortcut injection targeted a process. No physical-key result is inferred.

| Run | Observed outcome |
| --- | --- |
| First automation before frontmost verification | One ordinary and one unauthorized synthetic secret delivery. No panel was found. The exact initial foreground state was not recorded. |
| Explicitly activated receiver | Cancel kept secret at zero. Ordinary delivered once. Allow once delivered one secret. A second attempt required another decision and Cancel kept the count at one. |
| Original self-posting batch | First operation timed out. No guard callback recorded for that request. 99 unattempted. |
| Restart and background | Two ordinary shortcuts suppressed with unverifiable destination. One ordinary delivered after foreground activation. The updated guard registers process taps for running selected apps even in the background. |
| UI-controlled batches | Two interrupted batches each confirmed one ordinary then timed out waiting for the next input. The UI controller also refused actions on stale window state. No additional deliveries counted for aborted starts. |
| Unpaced Debug driver | Two confirmed, third cancelled on focus notification. One missing ordinary, one timeout observed by both driver and receiver. Remaining 97 unattempted. |
| Paced A6 | 100/100 ordinary, 100 requests, 200 process callbacks including replay. Median 32.22 ms, p95 40.90 ms. |
| Paced A7 | 100/100 ordinary plus one separate preflight delivery. 101 requests, 202 callbacks. Median 18.84 ms, p95 29.11 ms. |
| Final fixture generation check | 100/100 ordinary, 100 requests, 200 callbacks. Median 19.39 ms, p95 30.96 ms. |

All completed batches used 100 ms pacing after acknowledgment. Each had
zero missing, duplicate, other, secret or timed-out deliveries. No aggregate
success rate mixes aborted preparations and issued shortcuts. Earlier failures
remain above. A6 redacted copy delivered nothing automatically. A subsequent
manual shortcut delivered one expected Other. A delayed fixture replacement
invalidated Allow once and another fresh shortcut delivered ordinary text.
Switching fields and returning cancelled the pending request. A7 confirmed
one explicit release, another warning, and no new delivery after Cancel.
Appending ordinary text then produced Ordinary 1 and Secret 1. In the rich
text control ordinary, cancelled Pushover, ordinary gave 2/0/0/0.
No independent coverage of window B, concurrent clipboard writers, system
peripheral input, forced process termination during replay or late AX events.

## Performance

Debug local receiver, AI disabled. Timings in milliseconds. The first and
second callback groups are successive groups of 100 mixed original and replay
callbacks. They are not hardware tap timings. The driver interval includes
AX acknowledgment and preparation of the next fixture. Receiver ready-to-edit
times include pacing. Metrics are diagnostic samples on this machine only.

| Metric | Median | p95 |
| --- | ---: | ---: |
| Baseline optimized 10 KiB, 0 registered | 1.208 | 1.576 |
| Baseline optimized 10 KiB, 1 registered | 10.734 | 10.905 |
| Final optimized 10 KiB, 0 registered | 1.107 | 1.347 |
| Final optimized 10 KiB, 1 registered | 10.608 | 10.838 |
| Final process callback group 1 | 1.0546 | 4.6223 |
| Final process callback group 2 | 0.9655 | 6.2722 |
| Initial clipboard capture | 0.5601 | 0.8301 |
| Destination verification | 1.1434 | 1.6078 |
| Final validation | 1.3159 | 6.3921 |
| Capture to replay request | 4.8693 | 10.7182 |
| Driver to observed acknowledgment | 19.39 | 30.96 |

Eleven one-second ps samples after A6 testing returned median and p95
0.0% CPU and 81,264 KiB RSS each. RSS exceeds 40 MiB and differs from
physical footprint. Wakeups, Instruments, Release idle memory and power
were not measured. Registered-secret performance remains outside this scope.

## Compatibility

| App | Result |
| --- | --- |
| SafeEyeReceiver | Directed Debug shortcuts tested in window A, both controls |
| ChatGPT | Installed ID verified. Operator observed blocking. Full delivery sequence pending. |
| Claude | Installed. Operator observed blocking. Full delivery sequence pending. |
| Codex | No separate Codex.app found under /Applications, NOT TESTED |
| Terminal | Installed, NOT TESTED |
| iTerm2 | No iTerm.app found under /Applications, NOT TESTED |
| Safari and Chrome | Installed, NOT TESTED |

No isolated AI client or terminal target was established. Browser access host
was unavailable for a verified local HTML tab. No live chat or shell was used.

## A7 independent read-only review

Locations below refer to the first review snapshot. Each prediction was checked
against the source. These findings do not establish an observed secret delivery.

| Priority and location | Expected and observed or predicted behavior | Follow-up |
| --- | --- | --- |
| P1 Warning.swift 11–22, 36–38 | Stale click should expire. It could invoke the newest callback. Static. | Require same live panel. Delayed click not reproduced. |
| P1 Destination.swift 34–37 | Ambiguous container should cancel. A generic AXGroup was accepted. Static. | Require text role and matching AXWindow. Policy and native controls passed. |
| P1 Clipboard.swift 71–86 | Ambiguous UTF-16 should require review. Missing BOM returned allow in a test. | Missing and conflicting BOM cases now review. |
| P1 ReceiverDriver.swift 33–54 and receiver 184–187 | Foreign generation could be used after selection. Static. | Check exact synthetic bytes within a stable generation before selecting. Recheck before posting. Private board and 100 delivery rerun passed. |
| P1 SafeEyeApp/main.swift 4–5 | Driver failures exited successfully. Static. | Failure exits 1. Check counts independently because ordinary delivery alone proves no guard activity. |
| P2 TransactionChecks.swift 29–30 | Test predicate was disconnected. Static. | Production uses valid and consume. Negative tests passed. |
| P2 SafeEyeReceiver/main.swift 84–93 | Earlier marker could be counted again. Static. | Account for the inserted range. Native append test passed. |
| P2 scripts/check.sh 10 | Search missed receiver and FileHandle. Static. | Extended search and separate review of stdout sites. |

The second review found no outstanding earlier P1 in production. Its last
driver race was addressed after review. See SECURITY.md for residual races.

## Historical record before Stage A

Environment reported macOS 27.2.1 arm64, Xcode 27.3, macOS SDK 27.3 and
Swift 6.4.4. The deployment target is macOS 26.0. No macOS 26 device was
tested.

| Check | Observation |
| --- | --- |
| Xcode Debug and Release | Both compiled under Apple Development and passed strict signature verification outside the sandbox. The designated requirements matched. |
| Initial marker probe | Operator reported ordinary 2, secret 0, other 0 and blocked 1. |
| Signed Pushover probe | Automatic CoreGraphics key events produced two ordinary deliveries, one Pushover block and no other deliveries. The receiver confirmed readiness. This is separate from the physical-key prototype check. |
| Swift core | 125 assertions passed, including simulated permission loss, clipboard changes, focus changes, disabled tap and rapid repeat handling. |
| Delivery accounting | 121 event sequences passed. These are logic tests. |
| Storage | Isolated test item passed save, reload, embedded match, update and deletion outside the development sandbox. |
| Foundation Models | One structured response succeeded outside the sandbox. Inside it, model availability was positive but inference failed. |
| Source logging check | No matching logging calls in application code. Runtime OS logs were not audited. |
| Menu | Operator observed Protection unavailable after an ad hoc rebuild. The separate diagnostic identified denied Accessibility access. The privacy service reported a stored code requirement mismatch. After a targeted consent reset and fresh approval, the Apple Development probe reported Tap enabled. |
| Third-party apps | No verified delivery results for ChatGPT, Claude, Codex, Terminal, iTerm2, Safari or Chrome. |

## Deterministic scanner

Optimized build on the local Mac. The input was 10 KiB of plain ASCII text.
Each row used 50 measurements after five warmups.

| Registered values | Median | p95 |
| --- | ---: | ---: |
| 0 | 1.297 ms | 1.912 ms |
| 1 | 10.841 ms | 10.953 ms |

The registered case exceeds the 5 ms target. The test scans every possible
offset with HMAC for each distinct registered length until its work budget is
exhausted. CPU at idle, footprint and end-to-end latency remain unmeasured.
See [Verification](Verification.md) for reproduction and outstanding checks.
