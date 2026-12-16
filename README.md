# SafeEye

**Keep your secrets yours.**

SafeEye pauses ⌘V in selected Mac apps to check for passwords, API keys
and other credentials. If something looks sensitive, you decide whether
to paste it. Checks run on your Mac, even offline.

**Experimental personal build** · Apple Silicon · macOS 26+ · Swift 6 · MIT

Free and open source. No account, telemetry or cloud fallback.
[Build from source](#build-from-source) · [Test it locally](#verification) ·
[Security limits](SECURITY.md)

## Why SafeEye?

I built SafeEye after accidentally pasting a Pushover API token into an AI
chat and having to revoke it. I wanted a chance to catch that mistake
while the text was still on my clipboard.

## What has been tested?

| Destination | Evidence |
| --- | --- |
| ChatGPT and Claude desktop | The developer observed blocked pastes in both apps on one Mac. Other versions and fields may behave differently. |
| SafeEyeReceiver | A local test app confirmed ordinary delivery and cancellation of a synthetic credential in separate tests. |
| Codex, terminals and browsers | Compatibility remains unverified. |

SafeEye covers selected ⌘V shortcuts. It cannot stop an agent reading a
file, inspect a message as you type or guarantee that a secret stays on
your Mac. See the [test record](docs/Results.md) for failed attempts and limitations.

## Features

- Native menu bar controls, pause, access status, session counters, app selection
  and optional launch at login.
- Local patterns for GitHub, OpenAI, Anthropic, AWS, Stripe, Cloudflare,
  JWT, bearer tokens, private keys, configuration values and Pushover.
- Protected Secrets for exact matches to user-registered values.
- Optional Apple on-device classification of ambiguous cases. Off by default.
- Cancel paste, Allow once or Copy redacted text. Copy replaces the entire
  clipboard with `[REDACTED]` and does not paste it.
- If extra formats prevent a complete check, **Copy Plain Text** may be
  available for one checked UTF-8 item. It discards formatting and all
  other clipboard formats. Press ⌘V again for a new check.
- A local synthetic receiver for delivery testing.

## How it works

The session tap suppresses a matching Command-V before scheduling analysis.
SafeEye checks the pasteboard generation, foreground process, focused AX
window and field. A background task checks keyed fingerprints, patterns and
context. Shannon entropy contributes to review only in credential-related
context. A clean result can replay a tagged shortcut to the original PID
after revalidation. Both block and review hold the paste for a decision.
Warnings expire after 20 seconds.

The optional SystemLanguageModel receives only a fixed topic label. A
LanguageModelSession uses an enumerated response schema. A two-second
deadline, unavailable model or error leaves a suspicious input under review.
The model cannot approve a paste.

## Requirements

Apple Silicon, macOS 26 or newer, Swift 6 and Xcode with a macOS 26+ SDK.
Apple Intelligence is optional. No third-party dependencies.

## Installation

Local build only. There is no published installer. Run one copy at a time.
Click the intended input field before pasting. A filled eye indicates a
recognized field in a selected app. An outline eye means the app is outside
the selection. A crossed eye means paused. A warning shield means the field
or the service is unavailable. Open the menu to see the last action.
“Paste requested” does not confirm delivery. Test each app with dummy data.

For tokens without a recognizable prefix, use **Protected Secrets → Register**
locally on your Mac. Never paste a real token into a chat for testing.
Only exact, unmodified values can match a registered fingerprint. Select
additional trusted applications in **Settings**. Selecting a browser applies
to every site in that browser. Launch at login is optional.

## Build from source

Use a valid Apple Development signing identity for repeatable permission
tests. On the first build, run the following from the repository root.

```sh
sh scripts/build.sh
open .build/Build/Products/Debug/SafeEye.app
```

The script selects the team from a single valid Apple Development identity
and writes only the team ID to the ignored .build/LocalTeam.xcconfig.
With multiple identities, select the desired team in Xcode. Keep the same
Apple Development identity for both configurations.

Alternatively, open SafeEye.xcodeproj, choose SafeEye and My Mac, then press Command-R.
Xcode's default Derived Data path can differ from the script's output.

Open Settings from the menu to choose applications. SafeEye resolves local
names and installation paths. A bundle ID selects
all installations sharing that ID. Verify the path on your Mac.
Safari, Chrome, Terminal and iTerm2 are opt-in. The list expresses intended
scope. It does not certify compatibility.

## Permissions

In System Settings → Privacy & Security → Accessibility, authorize the exact
build you intend to test. This grants broad control of other apps. Ad hoc
signatures can require fresh consent after rebuilding. Use **Request or retry
access** in the menu. If prompted, allow clipboard access only if intended.
Missing AX focus or unreadable text can cancel a captured paste. The health
timer checks the tap and access every five seconds without reading the clipboard.

If a paste is cancelled because the field cannot be verified, click the editor
and wait for the filled eye icon before pressing Command-V again. SafeEye
rechecks focus for a few seconds while an editor loads. A cancelled paste
never resumes by itself. A filled eye indicates readiness to check a shortcut,
not confirmed delivery.

## Verification

Run `sh scripts/check-stage-a.sh` in a logged-in macOS session. Build both
SafeEye and SafeEyeReceiver in Xcode. Add SafeEyeReceiver.app in Settings.
**The receiver buttons replace your clipboard.** Use only synthetic data.
Press Reset, focus the first field and press Command-V once after each of
Ordinary, Secret and Ordinary. Choose Cancel paste on the Pushover warning.
Require two ordinary deliveries, no secret, other or duplicate deliveries
and a one-count increase in Secrets blocked. Repeat with the rich text view.
Check the [verification guide](docs/Verification.md) for negative controls,
timing, limitations and the independent Debug driver.

## Privacy

No accounts, network client, telemetry, prompt logs or clipboard history.
See [Privacy](PRIVACY.md) for storage, counters and Keychain handling.

## Security limitations

Typing, menu pastes, other shortcuts, file access by agents and rich paste
encodings can evade detection. HTML requires review. Simple RTF may pass
when its decoded text exactly matches the plain text. Focus and clipboard races remain
possible. Credentials can be missed. Never rely on one layer. Review
[Security](SECURITY.md) for exact matching limits and timing risks.

## Roadmap

See the [local validation record](docs/Results.md) for measured results and remaining gaps.
The [roadmap](ROADMAP.md) covers local validation and later milestones.
Agent hooks and browser extensions are outside this build.

## Contributing

Read [AGENTS.md](AGENTS.md). Use synthetic reproductions only. **Report a
problem** offers a blank template. GitHub navigation is disabled until a
repository URL exists. Never submit private prompts or credentials.

## License

[MIT](LICENSE)
