# Local validation record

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
