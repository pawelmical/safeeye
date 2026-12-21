# Privacy

SafeEye is local. It has no accounts, server, telemetry, external AI API or
clipboard history. It reads text for intercepted Command-V operations in
selected apps. A session event tap sees key-down and mouse-down events across
the session. SafeEye uses these to recognize the shortcut and invalidate
pending work. It does not record keystrokes or mouse activity.

Scans use transient strings in memory. A credential is never intentionally
written to disk or logs. Swift strings do not guarantee secure erasure.
For Chromium copies, SafeEye also reads the source URL and binary frame
identifier when present. It checks them locally and includes their bytes
in the short-lived clipboard digest. It does not open or retain the URL.
SafeEye cannot control OS paging, crash capture, target app behavior, other
clipboard utilities or Universal Clipboard. The original clipboard persists
after blocking. Copy Redacted Text overwrites it with a single placeholder.
Copy Plain Text and Continue as Plain Text explicitly replace the clipboard
with the checked text only. Continue also requests a paste after revalidation.
The optional plain text fallback can do this automatically for unsupported
HTML or RTF formatting, or a web archive from Safari, after the text passes
inspection. This preference
is stored locally and disabled by default. Clipboard formatting is not restored.
Paste Sensitive Text Once explicitly does the same with flagged, unredacted
text, including potential secrets. The text remains on the clipboard.
This can make it available to other clipboard utilities. SafeEye suppresses
this option for recognized privacy markers. It cannot recognize every custom marker.

Settings include selected bundle IDs, pause state, AI preference and a flag
indicating registered secrets. The device-local Keychain item contains a
random 256-bit key, HMAC-SHA256 digests and UTF-8 byte lengths. The original
values cannot be displayed from the registry. Remove entries in Protected
Secrets before uninstalling. Removing the app alone may leave the Keychain item.

In-memory session counters, the latest warning category and format contain no
clipboard excerpts. With AI enabled, only a fixed topic label selected by
the scanner goes to Apple's on-device SystemLanguageModel. There are no tools
or cloud fallbacks. The manual report template contains no diagnostics.
The optional receiver test overwrites the clipboard with synthetic samples
and shows counters in two native windows. The separate Debug driver reads the
receiver status label and clipboard version. The opt-in Debug warning test
also checks the sibling guard's warning controls and activates a button
through Accessibility for the armed synthetic fixture. Debug --metrics writes fixed
operational messages and timing summaries to stdout. Only enable it for tests.
AX observers examine foreground focus identity and roles in selected apps.
If the field is unavailable and the app reports its manual accessibility
flag as disabled, SafeEye can request that the foreground process expose
its accessibility tree using [AXManualAccessibility](https://www.electronjs.org/docs/latest/tutorial/accessibility).
In ChatGPT (`com.openai.codex`), if the focused window is available but the
focused element returns no value, SafeEye can also enable the app's
`AXEnhancedUserInterface` flag when it is off and writable. SafeEye still
requires a fresh, verified text field before allowing a paste.
This can increase the client's resource use. It does not grant system access.
SafeEye does not turn off accessibility features other clients may rely on.
SafeEye does not query text values or titles there. The test driver alone
checks its own receiver window title. Transient SHA-256 digests stay in memory.

On macOS 27.3 or later, SafeEye checks the macOS permission for each
selected target separately. The menu bar activity indicator is controlled
by macOS. A listed application does not establish that its clipboard or
document contents were read. SafeEye stores the last observed operating
system version locally to run a startup check after changes. That check
does not inspect the clipboard, enter text or send a test keystroke.
