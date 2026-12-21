# Verification guide

## Automated checks

Run `sh scripts/check-stage-a.sh` in a GUI session. This includes `sh scripts/check.sh`,
the everyday paste corpus,
private pasteboard tests, identity, AX role, policy and cancellation checks. This compiles Swift 6
executables directly with the installed compiler. No packages are installed.
The native clipboard test writes synthetic fixtures to a uniquely named
pasteboard. If the private write fails, run the full script from Terminal
in the logged-in desktop session. A restricted runner can deny this write.
The command exits with a failure until the native checks actually run and pass.
Running the clipboard binary without `--native` covers only the in-memory cases.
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

For ChatGPT, check the first activation separately from a warmed session.
With SafeEye running, open a fresh ChatGPT process, click the composer and
wait up to five seconds for the filled eye. A paste attempted before the
field is ready must stay cancelled. Once ready, press ⌘V again with a
fabricated ordinary fixture and confirm exactly one edit. Repeat with a
synthetic credential, cancel the warning and check for zero edits. Do
not submit the draft. Repeat the ordinary control. Switching windows
during a pending decision must cancel it. Record the client version and
distinguish field readiness from observed edits.

Quit other copies. Run the receiver test in README. Confirm the destination
counts after each step. An ordinary delivery both before and after the
block is essential. Use the separate SafeEyeReceiver target. With protection paused,
require one Secret delivery after Reset, Secret and Command-V. Re-enable
protection and repeat the sequence from README. Use Reset between scenarios.
Use Delayed after Secret to replace the fixture two seconds later. Decide only
after Ordinary ready. Require zero changes. Repeat with a field change and
a window switch while the warning is visible. Test reusing Continue Once by
pressing Command-V again without replacing the clipboard. Require a new warning.

For each selected app, use an empty unsent draft or offline local text field
with no private content. In a terminal use only a harmless single line with
no trailing newline and never press Return. Test an ordinary string, then
a synthetic credential assignment, then ordinary text. Check the actual
destination on each attempt. Test Cancel, Continue Once and Copy Redacted Text
separately. Verify that changing the field, window, active app or clipboard
while a warning is open prevents replay. Repeat rapidly. Record OS, app
version, permissions, counts and outcome, never the clipboard contents.
Check status after revoking Accessibility, disabling the tap and restarting.
Turn on Secure Keyboard Entry in Terminal, switch to a selected app and
confirm the menu shows "Secure input hides ⌘V" and a one-time notice.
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

With Cancel on the warning, require Ordinary 2, Secret 0, Other 0.
Test Continue Once in a fresh run and require exactly one secret delivery.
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
Check consent in System Settings. Do not reset system permissions as part of testing.

## Clipboard diagnosis

When a real copy gets an unexpected warning, copy it again and run the Debug
build once. It prints the pasteboard type names, the byte counts of the types
SafeEye reads and SafeEye's decision, never clipboard content. It does not
fetch opaque types or load Protected Secrets, and the Release build omits it.

```sh
"$PWD/.build/Build/Products/Debug/SafeEye.app/Contents/MacOS/SafeEye" --diagnose-clipboard
```

## Automated native receiver

Build both Debug schemes with the same derived data directory. Quit other
copies. These commands restrict the test instance to the receiver and enable
timings. The scope override expires when that instance exits. Normal apps
are outside protection during this run. Keep stdout files private and use
new paths for every run because open may append.

```sh
xcodebuild -project SafeEye.xcodeproj -scheme SafeEyeReceiver -configuration Debug -derivedDataPath "$PWD/.build" build
dir="$PWD/.build/Build/Products/Debug"
open -n --stdout "$PWD/.build/guard-session.txt" "$dir/SafeEye.app" --args -apps '(pl.safeeye.receiver)' -paused NO --metrics
open "$dir/SafeEyeReceiver.app"
```

Prepare the following command first. Run it with a short launch delay, then
activate Receiver A and click 100 mixed or 100 plain before the driver starts. The delay
only allows window switching. The driver requires a ready label and the field
must remain focused. This test overwrites the clipboard 100 times.

```sh
sleep 5 && open -g -n -W --stdout "$PWD/.build/driver-session.txt" "$dir/SafeEye.app" --args --drive-receiver
```

The Debug driver runs as a second process. It posts only to the frontmost
sibling receiver after checking PID, URL, ID, field and clipboard generation.
A test-only loop waits up to three seconds for each status label change,
with 100 ms pacing after acknowledgment. The receiver has a separate 15 s
watchdog. Compare the final receiver counters with the driver outcome,
100 guard requests and 200 process shortcuts including replays. Check for
late or duplicate changes. Neither launch success nor ordinary delivery alone
proves protection. Also require the secret and paused negative controls.
Keep every failed run. Driver timing includes AX acknowledgment. Receiver
ready-to-edit time includes pacing. Physical Command-V needs a separate test.
Quit the test instance and relaunch SafeEye normally to restore selected apps.

The mixed run cycles through UTF-8, formatted HTML, syntax-highlighted
HTML with UTF-16, a native URL with title and an HTML link. For an automated
start, launch a fresh Debug receiver with `--arm-mixed` before the driver.
For each single-paste check, start a fresh receiver and run the Debug
driver with `--drive-receiver` plus the option below. Leave Receiver A in
front. Only use these flags with the synthetic fixtures.

| Receiver | Driver | Required independent observation |
|---|---|---|
| `--arm-hold` | `--expect-delivery` | Guard closed or paused, one synthetic secret received |
| `--arm-list-secret` | `--expect-delivery`, `--check-cancel` or `--check-once` | Repeat the hold checks with a fabricated Chromium list, synthetic source URL and binary frame identifier |
| `--arm-hold` | `--check-hold` | Guard held a paste, no edit for 22 seconds, check actual cancellation reason |
| `--arm-hold` | `--check-once` | Click Continue Once on the receiver warning, one request and one secret received |
| `--arm-extra` | `--check-plain` | Click Continue as Plain Text, one request, a new generation and one ordinary delivery |
| `--arm-sensitive` | `--check-sensitive` | Click Paste Sensitive Text Once, one request, a new generation and one synthetic secret edit |
| `--arm-hold` | `--check-cancel` | Click Cancel, check the cancel decision and 22 seconds with no edit |
| `--arm-image` | `--check-hold` | Image-only clipboard: guard metrics show `Paste requested` with no `Paste held`, no warning panel, and the text field stays unchanged for 22 seconds |
| `--arm-link-preview` | `--expect-ordinary` | Safari link shape (text, URL and a LinkPresentation archive): guard metrics show `Paste requested` with no `Paste held`, no warning panel, and one ordinary delivery within 3 seconds with an unchanged generation |
| `--arm-history-marker` | `--check-plain` with `--exercise-warning <guard-pid>` | Plain text with a clipboard history marker (`org.nspasteboard.TransientType`): a held paste, a Continue as Plain Text button, one request, a new generation and one ordinary delivery |
| `--arm-safari-selection` | `--check-plain` without AXPress, guard `-stripFormatting YES` | Safari selection shape (web archive, WebKit data, unparsable HTML, text): guard reports `Plain text paste requested` with no `Paste held`, a new generation and one ordinary delivery |
| `--arm-list-secret` | `--check-cancel --exercise-warning <guard-pid>`, guard `--debug-disable-taps-after 4`, driver after 10 s | Guard reports `Tap disabled by input · protection restarted`, then holds and cancels the secret |
| `--arm-hold` then `--arm-list-secret` | `--check-hold`, then `--check-cancel --exercise-warning <guard-pid>`, guard `--debug-stall-once` | The first ⌘V blocks the callback for 3 s and macOS disables the process tap without notice. The health check reports `Tap disabled · protection restarted` within 5 s and the second paste is held |
| `--arm-hold` | `--expect-delivery` while a helper process calls `EnableSecureEventInput` | Negative control: guard reports `Secure input on · ⌘V hidden`, never sees the shortcut, and the synthetic secret arrives. Repeat after `Secure input off`: the secret is held |

For these last four button cases, append `--exercise-warning <guard-pid>`
to the Debug driver arguments to press the real button using AXPress. Use
only the matching Debug guard process scoped to the sibling test receiver.
Require a hold, a decision, the expected number of requests and the
receiver result. Check driver stdout directly, since open can exit zero
even when the driver fails. AXPress does not test physical mouse routing.

To test automatic plain fallback, add `-stripFormatting YES` to the Debug
guard arguments. Use `--arm-format` with `--check-plain` **without** AXPress.
Require a new clipboard generation, a single ordinary edit, and a guard
report of "Plain text paste requested" without a held paste. Repeat with
`--arm-format-secret` and `--check-cancel --exercise-warning <guard-pid>`.
Require a held paste, a Cancel decision and no receiver edit for 22 seconds.

Use Extra format to repeat manually. Copy Plain Text must leave the field
unchanged until another shortcut. Cancel must leave both field and clipboard
unchanged. After switching fields or changing the clipboard, neither action
may cause a replay. Discard interrupted trials and report them separately.
