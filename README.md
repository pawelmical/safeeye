# SafeEye

**Keep your secrets yours.**

An experimental, free macOS menu bar utility that checks text before selected
Command-V pastes. SafeEye is an additional precaution. It cannot provide
complete data loss prevention.

## Why SafeEye?

An accidental paste of a Pushover API token into an AI chat required revocation.
SafeEye gives you a chance to stop a similar mistake before the shortcut
reaches the destination.

## Features

- Native menu bar controls, pause, access status, session counters, app selection
  and optional launch at login.
- Local patterns for GitHub, OpenAI, Anthropic, AWS, Stripe, Cloudflare,
  JWT, bearer tokens, private keys, configuration values and Pushover.
- Protected Secrets for exact matches to user-registered values.
- Optional Apple on-device classification of ambiguous cases. Off by default.
- Cancel paste, Allow once or Copy redacted text. Copy replaces the entire
  clipboard with `[REDACTED]` and does not paste it.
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
An eye indicates a running tap, a crossed eye means paused and a warning
shield indicates unavailable protection. Verify actual delivery for each app.

## Build from source

Use a valid Apple Development signing identity for repeatable permission
tests. On the first build, run the following from the repository root.

```sh
sh scripts/build.sh
open .build/Build/Products/Debug/SafeEye.app
```

The script selects the team from a single valid Apple Development identity
and writes only the team ID to the ignored .build/LocalTeam.xcconfig.
With multiple identities, select the desired team in Xcode. To build without
a certificate, choose Sign to Run Locally in Xcode. A changed ad hoc binary
may require fresh permission. Do not mix builds during a receiver test.

Open SafeEye.xcodeproj, choose SafeEye and My Mac, then press Command-R.
Xcode's default Derived Data path can differ from the script's output.

Open Settings from the menu to choose applications. Default bundle IDs cover
ChatGPT, Codex and Claude. Add the installed app manually if its ID differs.
Safari, Chrome, Terminal and iTerm2 are opt-in. The list expresses intended
scope. It does not certify compatibility.

## Permissions

In System Settings → Privacy & Security → Accessibility, authorize the exact
build you intend to test. This grants broad control of other apps. Ad hoc
signatures can require fresh consent after rebuilding. Use **Request or retry
access** in the menu. If prompted, allow clipboard access only if intended.
Missing AX focus or unreadable text can cancel a captured paste. The health
timer checks the tap and access every five seconds without reading the clipboard.

## Verification

Run `sh scripts/check.sh` for the core suite, delivery accounting, source
logging check and benchmark. See the [verification guide](docs/Verification.md)
for Keychain, model, Instruments and per-application tests.

Quit the menu app before running the separate receiver test.

```sh
open -n .build/Build/Products/Debug/SafeEye.app --args --probe
```

The buttons overwrite the system clipboard. Start with fresh counters.
Keep the receiver frontmost. Press physical Command-V once after each button
and wait for counters to settle.

| Button | Ordinary received | Secret received | Other received | Guard blocked |
| --- | ---: | ---: | ---: | ---: |
| Copy ordinary fixture | 1 | 0 | 0 | 0 |
| Copy synthetic secret | 1 | 0 | 0 | 1 |
| Copy ordinary fixture | 2 | 0 | 0 | 1 |

These are acceptance criteria. A warning alone cannot prove suppression.
The operator confirmed the sequence on the initial literal-marker prototype.
The signed build passed an automated Pushover receiver check with synthetic keystrokes.
Close the probe and relaunch normally to use the menu bar.

## Privacy

No accounts, network client, telemetry, prompt logs or clipboard history.
See [Privacy](PRIVACY.md) for storage, counters and Keychain handling.

## Security limitations

Typing, menu pastes, other shortcuts, file access by agents and rich paste
representations can bypass inspection. Focus and clipboard races remain
possible. Credentials can be missed. Never rely on one layer. Review
[Security](SECURITY.md) for exact matching limits and timing risks.

## Roadmap

See the [local validation record](docs/Results.md) for measured results and remaining gaps.
The [roadmap](ROADMAP.md) covers local validation and later milestones.
Agent hooks and browser extensions are outside this build.

## Contributing

Read [AGENTS.md](AGENTS.md). Use synthetic reproductions only. Report a
problem offers a blank template. GitHub navigation is disabled until a
repository URL exists. Never submit private prompts or credentials.

## License

[MIT](LICENSE)
