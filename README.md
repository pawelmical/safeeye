# SafeEye

**Keep your secrets yours.**

SafeEye pauses ⌘V in selected Mac apps to check for passwords, API keys
and other credentials. If something looks sensitive, you decide whether
to paste it. Checks run on your Mac, even offline.

**Experimental personal build** · Apple Silicon · macOS 26+ · Swift 6 · MIT

Free and open source. No account, telemetry or cloud fallback.
[Quick start](#quick-start) · [Test it locally](#verification) · [Troubleshooting](#troubleshooting) ·
[Security limits](SECURITY.md)

## Why SafeEye?

I built SafeEye after accidentally pasting a Pushover API token into an AI
chat and having to revoke it. I wanted a chance to catch that mistake
while the text was still on my clipboard.

## What has been tested?

| Destination | Evidence |
| --- | --- |
| ChatGPT and Claude desktop | On one Mac, the developer confirmed ordinary text pasted without warnings and separately observed blocked pastes in both apps. Other versions and fields may behave differently. |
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
- **Settings → Use plain text when formatting can’t be verified** is off by
  default. Enable it to paste checked plain text without a formatting prompt
  when the HTML or RTF reader cannot verify the formatting, for example for
  most text copied from Safari. This replaces
  the clipboard permanently, even if the destination later rejects the paste.
  Detected credentials and conflicting decoded text still require a decision.
- **Cancel** stops the paste. **Continue Once** requests one paste into
  the original field. **Copy Redacted Text** replaces the entire
  clipboard with `[REDACTED]` without pasting.
- **Continue as Plain Text** discards other formats, replaces your clipboard
  with the checked text and requests one paste. **Copy Plain Text** only
  replaces the clipboard. Neither option restores the previous contents.
  When only another format triggered a warning, Continue as Plain Text
  discards it and sends only the independently checked text.
- **Paste Sensitive Text Once** appears when the text itself was flagged
  and extra formats prevent the normal paste. This sends the **unredacted**
  text to the indicated app and replaces the clipboard. Choose Cancel unless
  you intend to share that text.
- Only Cancel is available when the copying app marked the content as
  private, such as a password manager, or when there is no single plain
  text SafeEye could check, such as several copied files.
- A local synthetic receiver for delivery testing.

## How it works

The session tap suppresses a matching Command-V before scheduling analysis.
SafeEye checks the pasteboard generation, foreground process, focused AX
window and field. A background task checks keyed fingerprints, patterns and
context. Shannon entropy contributes to review only in credential-related
context. A clean result can replay a tagged shortcut to the original PID
after revalidation. Both block and review hold the paste for a decision.
Warnings expire after 20 seconds. **Last warning** shows the category and
source of a decision without retaining the pasted text.

The optional SystemLanguageModel receives only a fixed topic label. A
LanguageModelSession uses an enumerated response schema. A two-second
deadline, unavailable model or error leaves a suspicious input under review.
The model cannot approve a paste.

## Requirements

- Apple Silicon Mac running macOS 26 or later.
- Full [Xcode](https://developer.apple.com/xcode/) with Swift 6 and a macOS 26 or newer SDK.
- An Apple Development signing identity on this Mac for the build instructions below.

Apple Intelligence is optional. SafeEye has no third-party dependencies.

## Quick start

SafeEye is available as source code. There is no downloadable installer yet.
If you already use Xcode and have one valid Apple Development identity,
[build the app](#build-from-source), then [grant access](#permissions).

### Set up Xcode

1. Install Xcode, open it once and finish installing any required components.
2. In **Xcode → Settings → Locations → Command Line Tools**, select the installed Xcode.
3. In **Xcode → Settings → Apple Accounts** (called **Accounts** in some versions),
   sign in with your Apple Account and select your team. Open **Manage Certificates**.
   If you need a development certificate, choose **+ → Apple Development**.
4. In Terminal, run `security find-identity -v -p codesigning`. Look for a valid
   **Apple Development** entry. If you have several, see [Troubleshooting](#troubleshooting).

## Build from source

In Terminal, run these commands from the folder where you want to keep the project.
The signing script writes your local team ID to the ignored file
`.build/LocalTeam.xcconfig`.

```sh
git clone https://github.com/pawelmical/safeeye.git
cd safeeye
sh scripts/team.sh
```

If the script succeeds, build the Release app and reveal it in Finder.

```sh
xcodebuild -project SafeEye.xcodeproj -scheme SafeEye -configuration Release \
  -derivedDataPath "$PWD/.build" -destination 'platform=macOS,arch=arm64' build
open -R .build/Build/Products/Release/SafeEye.app
```

After **BUILD SUCCEEDED**, copy **SafeEye.app** into **Applications** and open
it from there. Keep one copy running. When updating, quit SafeEye before
replacing the app and use the same signing identity.

<details>
<summary>Developer alternative — Debug build</summary>

From the repository root, run the following commands. The script runs
`team.sh` automatically if the local team file is missing.

```sh
sh scripts/build.sh
open .build/Build/Products/Debug/SafeEye.app
```

You can also open `SafeEye.xcodeproj`, select **SafeEye → My Mac** and press
**⌘R**. Xcode may put this build in a different Derived Data folder.
Quit other copies before running it.

</details>

## First launch

Look for an eye or shield in the macOS menu bar. SafeEye has no Dock icon.
Open **Settings…** in that menu and check the names and paths of the apps you
want to protect. Use **Add application…** if an app is missing. A selection
covers all installations sharing the same bundle ID. Selecting a browser
covers every site in it. Safari, Chrome, Terminal and iTerm2 are opt-in.

## Permissions

1. In **System Settings → Privacy & Security**, open **System & App Protection
   Override** on macOS 27.3 or later. On earlier versions open **Accessibility**.
2. Select the running copy of SafeEye. If missing, use **+** and choose the
   app you launched. On 27.3 or later use **Choose Apps** where available
   and allow the clients you want checked. SafeEye’s own selection and
   macOS permissions are separate. Check both in **Settings…**.
3. Return to SafeEye and choose **Request or retry access** if shown.
   If macOS asks for clipboard access, SafeEye needs it to inspect a paste.
   A target permission alone does not establish keyboard interception or
   replay. Check the menu and run the receiver test before relying on it.

macOS 27.3 can display a blue activity indicator for this access. Expand it
to see which apps are involved. The global keyboard and mouse tap remains
active while protection is running. SafeEye checks clipboard data only for
intercepted pastes in selected apps. See [update verification](docs/macOS-compatibility.md).

Click an editable field in a selected app. A **filled eye** means SafeEye
is ready to check ⌘V. Verify delivery in the field itself.

## Verification

### Quick check

Use an empty, unsent draft in a selected app. Copy each line separately
as plain text. Never test with a real credential or press Return.

1. Paste `SafeEye test` with ⌘V. It should appear once without a warning.
2. Copy the synthetic example below and press ⌘V. Choose **Cancel**
   in the warning. Confirm that the draft still contains only the first line.
3. Copy `SafeEye test` again and press ⌘V once. Confirm exactly one more
   copy appears. Discard the draft.

```text
pushover_token=aB3aB3aB3aB3aB3aB3aB3aB3aB3aB3
```

If the warning mentions formatting, use the local receiver below to test
without browser clipboard formats. A warning alone does not confirm blocking.

<details>
<summary>Local receiver and automated checks</summary>

From the signed project directory in a logged-in macOS desktop session, run:

```sh
sh scripts/check-stage-a.sh
xcodebuild -project SafeEye.xcodeproj -scheme SafeEyeReceiver -configuration Release \
  -derivedDataPath "$PWD/.build" -destination 'platform=macOS,arch=arm64' build
open .build/Build/Products/Release/SafeEyeReceiver.app
```

In SafeEye, add **SafeEyeReceiver** via **Settings… → Add application…**.
The app is in `.build/Build/Products/Release` under the repository root.
Use **⌘⇧G** in the file picker to enter the full path.

**The receiver buttons replace your clipboard.** Press Reset and focus the
first field. Click Ordinary, Secret and Ordinary in sequence, pressing ⌘V
after each button. Choose Cancel on the Pushover warning. Expect two
ordinary deliveries, zero secret, other or duplicate deliveries and a one-count
increase in Secrets blocked. Repeat with the rich text view.
See the [verification guide](docs/Verification.md) for negative controls,
timing, limitations and the independent Debug driver.

</details>

## Launch at login

Open the installed copy from Applications and enable **Launch at login**
in its menu. If **Approve in Login Items** appears, click it and approve
SafeEye in System Settings. Check for the menu bar icon after your next login.

For unprefixed tokens, use **Protected Secrets… → Register** on your Mac.
Only exact, unmodified values can match a registered fingerprint.

## Troubleshooting

| Symptom | What to do |
| --- | --- |
| `xcodebuild` cannot find Xcode or the SDK | Check [Xcode setup](#set-up-xcode) and run `xcodebuild -showsdks`. |
| `Select a unique Apple Development team manually in Xcode` | If no identity is available, create one in Xcode. With several identities, open the project, select the SafeEye target and choose your team in **Signing & Capabilities**. Repeat for SafeEyeReceiver if needed. Build with ⌘R. |
| Outline eye or crossed eye | Select the current app in **Settings…** or turn protection back on. |
| Shield or cancelled paste | Check the menu for the last action. Verify [permissions](#permissions) for the running copy and target, click the editor and wait for the filled eye. Press ⌘V again. Cancelled pastes never resume automatically. |
| Extra formats prevent inspection | Choose **Continue as Plain Text** if you are comfortable losing formatting. If unavailable, copy a smaller plain text selection. |
| “Paste requested” but the field is empty | Check the destination and try the local receiver. A replay request does not confirm delivery. |

## Uninstall

1. Turn off **Launch at login**. To remove registered fingerprints, open
   **Protected Secrets…** and choose **Remove** for each entry before quitting.
2. Choose **Quit SafeEye** and remove SafeEye from the [applicable permissions list](#permissions).
3. Move the installed app to the Trash. The source checkout and local builds
   are separate. Preferences and the local Keychain item can remain after removal.

## Privacy

No accounts, network client, telemetry, prompt logs or clipboard history.
See [Privacy](PRIVACY.md) for storage, counters and Keychain handling.

## Security limitations

Typing, menu pastes, other shortcuts, file access by agents and rich paste
encodings can evade detection. While another app holds secure input, for
example Terminal with Secure Keyboard Entry on, macOS hides ⌘V from SafeEye.
The menu then shows **Secure input hides ⌘V**. If macOS disables the
keyboard check, SafeEye restarts it within about five seconds. Image-only pastes are not scanned, so a
screenshot of a credential is not detected. Link preview images are not read either.
SafeEye checks HTTP(S), mailto and tel links and one layer of
percent encoding. Simple HTML and RTF may pass when the decoded text
matches the plain text. Complex markup may still interrupt a paste. Focus and clipboard races remain
possible. Credentials can be missed. Never rely on one layer. Review
[Security](SECURITY.md) for exact matching limits and timing risks.

## Roadmap

See the [local validation record](docs/Results.md) for measured results and remaining gaps.
The [roadmap](ROADMAP.md) covers local validation and later milestones.
Agent hooks and browser extensions are outside this build.

## Contributing

Read [AGENTS.md](AGENTS.md). Use **Report a problem** to copy a blank
template and submit ordinary bugs through [GitHub Issues](https://github.com/pawelmical/safeeye/issues).
Use synthetic examples only. Never publish private prompts or credentials.
See [SECURITY.md](SECURITY.md) for sensitive reports.

## License

[MIT](LICENSE)
