# Security boundary

SafeEye is an experimental safeguard against accidental text pastes.
Do not rely on it for intentional exfiltration, hostile local processes,
complete DLP or guaranteed detection. Revoke exposed credentials at their issuer.

## Coverage

Only physical V (virtual key 9) with Command and without Shift, Option or
Control in selected frontmost bundle IDs is considered. Layout remapping,
secure input, contextual menus, typing, automation, file reads, drag and drop,
alternate paste shortcuts and app-specific clipboard access can bypass it.
An app can consume rich text or another pasteboard representation that differs
from the plain string inspected by SafeEye. Missing focus or text cancels a
captured paste. Images and file pastes can be disrupted.

## Timing

The tap suppresses key-down and schedules work. The first AX window and
focused element are sampled after suppression. Focus before that sample can
race the scan. Process, window, focus, access, tap and pasteboard generation
are rechecked before a tagged key pair is sent to the PID. Posting is not
atomic with the target's later clipboard read. The tag prevents recursion,
not spoofing. Repeated pastes while busy are dropped. A post request cannot
prove delivery. The receiver uses a single window-wide handler.

A disabled tap or revoked permission can allow events through. Tap callbacks
and a five-second health timer update status. Delays are possible. A running
tap alone cannot establish that a specific app supports all AX queries.
Ad hoc signatures can invalidate Accessibility or Keychain permissions on rebuild.

## Detection

Patterns and entropy heuristics have false positives and false negatives.
A bare random Pushover value may need explicit registration. Protected Secrets
matches exact UTF-8 bytes at any offset including within a larger word. Changes
in normalization, escaping, encoding, inserted whitespace or case can evade
matching. Up to 32 entries of 4–512 bytes are supported. More than 1 MiB or
exhausting 100,000 candidate windows triggers review. No automatic approval
follows an incomplete scan. A user can explicitly override a warning once.
AI can escalate review to block and cannot authorize a paste. Timeout limits
waiting, although system inference may finish asynchronously after cancellation.

Use synthetic reproductions only. No private reporting channel is configured.
Do not publish secrets, private prompts, screenshots of credentials or raw logs.
