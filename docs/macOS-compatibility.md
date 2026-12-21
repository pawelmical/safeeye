# Checking SafeEye after a system change

Run this checklist after a macOS, SDK or Xcode update. Repeat client checks
after changes to a protected application. Record results in docs/updates.

## Automatic checks

On first enabled launch or after a system version change, SafeEye checks
the installed selected apps for permission and reports missing access,
startup failure or unavailable optional AI. Normal installation checks
Keychain, event posting and the session tap. Field checks happen when a
selected application is active. The stored OS version records an attempt.
It does not certify delivery. No test input is generated at launch.

From a logged-in Mac with Xcode and the signing setup from the README, run
`sh scripts/check-compatibility.sh`. This records tool versions on stdout,
runs Stage A with private pasteboards, builds both apps in Debug and
Release, and checks their signatures. Use a clean checkout for release
qualification. A failed or skipped native test stays open.

## Live checks

- Read Apple release notes and compare the SDK declarations for AX trust,
  event taps and event posting. Check the actual permission pane and menu.
- On 27.3+, test one allowed and one denied target in a separate test account.
  Verify that only the denied app needs access. Change permission while a
  decision is pending. No stale paste may be released. Recheck after granting.
  On older systems test global trust. Verify posting and field readiness separately.
- Follow [receiver verification](Verification.md). Use only fabricated data.
  Record an unguarded control, 100 ordinary edits, a held credential, zero
  secret edits on cancellation, then another successful ordinary control.
  The live receiver replaces the general clipboard.
- Test physical shortcuts, immediate app switching, focus changes, lock,
  wake and permission recovery. Record client versions and actual edits.
  Never send a draft. Measure idle CPU, memory and paste latency separately.
- For indicator attribution, use an isolated login session with no other
  SafeEye copies or automation. Record the expanded panel before testing,
  then separately after trust checks, session tap, process tap, AX observer,
  field query and receiver replay. Return to baseline between trials. A
  recent entry can outlast the operation. Record only categories and timing.
- A foreground-only tap must pass the first-shortcut test during activation
  before replacing continuous interception. Test both a new process and
  an already running one. Never disable a user's protection to run this test.

[Apple permission changes](https://developer.apple.com/news/?id=oqng0zjk)
and [scoped access](https://support.apple.com/en-us/149699).
