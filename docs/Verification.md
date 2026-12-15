# Verification guide

## Automated checks

From the repository root run `sh scripts/check.sh`. This compiles Swift 6
executables directly with the installed compiler. No packages are installed.
The core suite uses synthetic material and injected model outcomes. It covers
all 64 combinations of process, window, focus, clipboard, trust and tap flags.
Those checks exercise the decision function, not macOS revocation. A second
suite enumerates receiver outcome sequences of length zero through four.
The logging check is a source search and cannot guarantee absence of OS logs.

Run `sh scripts/check.sh --model` for one on-device response with a predefined
topic. The direct smoke test reports framework errors separately from the
production timeout. Run `sh scripts/keychain.sh` to test storage using a
generated copy of Protected.swift with isolated service and preference names.
It creates a temporary item, exercises save, reload, matching and removal,
and deletes the test item. A restricted development sandbox may deny both
frameworks even when the OS reports model availability.

## Manual delivery

Quit other copies. Run the receiver test in README. Confirm the destination
counts after each step. An ordinary delivery both before and after the
block is essential. The original probe used a literal marker. The current
probe uses the Pushover rule, the actual scanner and an outcome pipe.

For each selected app, use an empty unsent draft or offline local text field
with no private content. In a terminal use only a harmless single line with
no trailing newline and never press Return. Test an ordinary string, then
a synthetic credential assignment, then ordinary text. Check the actual
destination on each attempt. Test Cancel, Allow once and Copy redacted text
separately. Verify that changing the field, window, active app or clipboard
while a warning is open prevents replay. Repeat rapidly. Record OS, app
version, permissions, counts and outcome, never the clipboard contents.
Check status after revoking Accessibility, disabling the tap and restarting.
Restore permissions manually only if intended. Verify Launch at login by
signing out and in only when convenient.

## Instruments

Use Product → Profile in Xcode with the Release configuration. Keep traces in
the ignored .build directory. With AI disabled, let the process settle for
30 seconds and capture 60 seconds of idle Time Profiler and Activity Monitor
data. Record CPU, wakeups and physical footprint. Repeat with AI enabled
but no paste. Check that no scan or model session runs while idle. Use
Allocations and VM Tracker before and after 100 synthetic pastes and during
a single ambiguous model request. Inspect Network connections for the app
process. Do not use real prompts or credentials in traces.

The command-line benchmark runs an optimized scanner over 10,240 ASCII bytes,
five warmups then 50 samples. It reports median and nearest-rank p95 for
zero and one registered length. It excludes pasteboard, event tap, AX,
Keychain loading, model inference and target delivery.

## Local browser fixture

Open Tests/browser-receiver.html from disk in Safari or Chrome after enabling
that browser in Settings. The page has a restrictive content security policy,
no remote resources, no storage and no form submission. It counts and discards
paste events. Copy the following synthetic lines individually, excluding the
line break, with the first line repeated as the final control.

```text
Hello from SafeEye 🧪
pushover_token=aB3aB3aB3aB3aB3aB3aB3aB3aB3aB3
```

With Cancel paste on the warning, require Ordinary 2, Secret 0, Other 0.
Test Allow once in a fresh run and require exactly one secret delivery.
Do not infer browser coverage from the native test receiver.

## When the permission switch is on but AX denies access

Check the running binary and its signature first. On this Mac, the privacy
service reported a mismatch between the saved code requirement and the new
SafeEye build after an ad hoc rebuild. The switch alone was misleading.

```sh
codesign --verify --strict .build/Build/Products/Debug/SafeEye.app
codesign -dr- .build/Build/Products/Debug/SafeEye.app
```

The second command may reveal the signing identity. Keep its output private.
Use the same Apple Development identity and bundle identifier across builds.
If a mismatch is confirmed, quit SafeEye and remove only its stale approval
in System Settings. With explicit user consent, the equivalent targeted
reset is `tccutil reset Accessibility pl.safeeye.probe`. Relaunch the intended
binary and grant fresh access through macOS. This reset revokes the previous
decision and grants nothing. Do not reset unrelated apps.

## Automated native receiver

Quit all copies first. Save anything important from the clipboard. The command
below deliberately replaces it three times. Do not interact with other windows
during the check. It requires the same Accessibility permission as the app.

```sh
open -n .build/Build/Products/Debug/SafeEye.app --args --probe --synthetic-check
```

The child sends a ready byte after installing its event handler. While the
child has focus, the parent posts synthetic Command-V key downs through the
HID event stream. It stops on a failed precondition or unexpected sequence.
The ordinary and synthetic inputs follow the session tap and scanner path.
The receiver reports actual reads over the pipe. Require Receiver ready,
Blocked 1 and “Two ordinary deliveries · one block · no other deliveries”.
Keyboard hardware, third-party focus behavior and the interactive warning
actions require separate manual testing. A failed manual run may leave
counters out of sequence. Start a fresh probe before retrying.
