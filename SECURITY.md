# Security boundary

SafeEye is an experimental safeguard against accidental text pastes.
Do not rely on it for intentional exfiltration, hostile local processes,
complete DLP or guaranteed detection. Revoke exposed credentials at their issuer.

## Coverage

Only physical V (virtual key 9) with Command and without Shift, Option or
Control in selected frontmost bundle IDs is considered. Layout remapping,
secure input, contextual menus, typing, automation, file reads, drag and drop,
alternate paste shortcuts and app-specific clipboard access can bypass it.
Settings resolve installed names and URLs. Selection covers every installation
with the selected bundle ID. Neither a name nor an ID authenticates a publisher.
The destination must be the same running application, PID, bundle ID and URL.
A session tap suppresses the shortcut. Process taps also handle directed events
for registered apps. Events before registration or outside these paths may escape.

## Clipboard

Snapshot limits are 16 items, 16 types per item and 1 MiB of supported bytes
in total. UTF-8, native UTF-16 and external UTF-16 with BOM are decoded.
Each supported representation and two combinations of plain items are checked.
A block wins over review. Different plain alternatives require review.
HTTP(S) URLs and URL titles are checked separately. Credential-bearing user
information blocks. An `@` before the first `/`, `?` or `#` after the scheme
counts as user information even when the URL does not parse. Raw and
once-percent-decoded links are scanned. Malformed escapes stay literal and
the rest are decoded. A link that a strict parser rejects, such as one with
unencoded letters like `ł`, a `|` or an apostrophe, gets the same user
information and parameter checks. Links in text never prevent replay. Past
64 links in one string, or with a link over 8192 UTF-16 units, the whole
string is decoded once and checked the same way. A URL representation can
replay only as one HTTP(S), mailto or tel URL without whitespace and up to
8192 UTF-16 units. Other schemes such as file or data, relative links and
surrounding text prevent original replay. Their decoded value is still
scanned, and the checked plain text can still be extracted.

A bounded HTML reader accepts only paired fragments up to 128 KiB, 2048 tags
and 24 nested elements. It recognizes simple text formatting, fixed syntax
highlighting labels, a small entity vocabulary and quoted HTTP(S) links.
Simple block and inline tags can carry one quoted `dir` attribute
(ltr, rtl or auto) and one quoted style. The presentation grammar accepts
bounded literal colors, background colors, font sizes, weights, font styles
and whitespace modes. Unknown declarations prevent rich replay.
A literal LF after a closing paragraph
can supply its break. For adjacent list items, SafeEye checks both the
separated and joined forms for credentials. Only separators introduced
by the parser may be omitted. Literal whitespace and explicit breaks stay.
Registered fingerprints are checked against the raw markup. Decoded text
must match a checked plain alternative for automatic replay. Only layout
whitespace may differ: each whitespace run compares as one line break or
one space. Both texts are scanned in full.
Link targets are scanned separately and differing visible labels require
review. An e-mail address that labels its own mailto link is the same text. Unknown markup gets a raw text scan and cannot replay as HTML.
No DOM, scripts, external resources or file references are loaded.

A restricted RTF reader accepts up to 128 KiB and
24 nested groups. It checks text, escapes and a subset of Cocoa formatting
without rendering markup or resolving resources. Both the raw representation
and decoded text must pass scanning. The decoded text must match a plain
alternative byte for byte in UTF-8 for automatic replay. Unsupported RTF,
including fields and attachments, cannot replay as RTF. Escapes, fragments,
alternate encodings and app-specific transformations can hide a credential.
The AppKit smart paste hint is read and included in the snapshot digest.
Only a zero-byte hint alongside nonempty plain text on the same item
qualifies as metadata. Other formats still undergo their own checks.
One item with plain text and HTML may include paired Chromium metadata.
The source must match `https://claude.ai/chat/<UUID>` exactly and pass
link and secret checks. The binary frame identifier must have a 20-byte
payload length prefix, a positive child ID and a nonzero 16-byte identifier.
Both representations enter the transaction digest. The binary identifier
is treated as metadata, not scanned as prose. These fields are forgeable
and never identify the target or exempt other representations from checks.
Safari adds a link preview (`com.apple.linkpresentation.metadata`) beside a
copied URL. It is read as a property list without decoding any object, and
every string in it is scanned, including the title, summary and URLs. Preview
image bytes are not read. The preview is accepted only on an item with
`public.url` and only within the 1 MiB limit. A missing, oversized or
malformed preview prevents replay. Universal Clipboard adds an empty
`com.apple.is-remote-clipboard` flag and a `public.text` copy. The flag
qualifies only beside nonempty plain text or image data, and `public.text`
only when it matches the UTF-8 text byte for byte.
WebKit and AppKit add a web archive (`com.apple.webarchive`), WebKit custom
data (`com.apple.WebKit.custom-pasteboard-data`) or flat RTFD
(`com.apple.flat-rtfd`) beside the text of a selection, as Safari and
TextEdit do. These copies are never fetched and never replayed. They count
as unverified formatting, so only the checked plain text can be pasted.
Opaque types are not fetched. Unknown types, decoding failures, oversized or
unreadable data prevent replay. This can interrupt ordinary rich or file
pastes. Providers may stall or allocate memory before byte limits can be checked.

A clipboard where every item holds only PNG, TIFF, JPEG, HEIC, HEIF, GIF,
WebP, BMP or AVIF data pastes without a prompt. SafeEye never reads the image
bytes, so text shown in an image and image metadata are not checked. SVG, PDF,
files and images that come with text, HTML, a source URL or any other type
keep the rules above.

The optional plain text fallback authorizes one replacement during inspection
when HTML or RTF parsing fails or a web archive, WebKit data or flat RTFD
copy is present. It requires a complete capture, one nonempty
UTF-8 item, a clean plain scan, no findings in the other scans and no known
conflict or unverifiable URL representation. Unsupported markup is scanned raw, so a hidden encoded value may
go undetected. The unverified representation is discarded before replay.
Unknown pasteboard types, invalid source metadata, privacy markers and
scanner limits do not trigger this automatic path. Changing the setting
cancels a pending transaction.

When extra formats prevent replay, the nonempty UTF-8 plain text of a
single item may be extracted after every representation is scanned.
Several items and failed text decoding (including truncated UTF-16)
prevent extraction. A known conflict between representations or an
unverifiable URL representation does not, but neither can trigger the
automatic path. A concealed or password marker, such as
`org.nspasteboard.ConcealedType` from a password manager, blocks the paste
and offers no paste action. Clipboard history markers such as
`org.nspasteboard.TransientType` and `AutoGeneratedType` count as unknown
types. Suspicious findings disable both ordinary plain text actions. A
credential warning or a scan limit on the plain text itself can instead
offer Paste Sensitive Text Once.
This explicit action shares the unredacted plain text, never an opaque
alternative. A finding only in an alternate representation does not grant
this option. If the warning is confined to a discarded representation,
Continue as Plain Text can separately authorize only a checked, unambiguous
UTF-8 item with an ALLOW verdict. This cannot replay the flagged format.
The source attribution
type org.nspasteboard.source is discarded only on explicit extraction.
The guard validates the original destination and clipboard before replacing
the data. Copy Plain Text stops there. All plain paste actions require
the exact expected bytes as the only representation, a new generation,
a matching digest and another destination check before requesting a paste.
The original is never restored, even on failure. The check, clear, write
and paste are separate operations. Another process can race them.

## Timing

A foreground AX observer caches the focused window and field before capture.
Only AXTextField and AXTextArea with a matching AXWindow are accepted.
Applications with partial AX support may be unusable with protection enabled.
Notifications invalidate the generation even after a return to the same field.
An observed left click outside the warning also invalidates the cached field.
If a new shortcut arrives during the 35 ms post-click refresh, the previous
identity can constrain it only. The first new sample must confirm the same
process, window and field within the click generation. A missing first
sample or a changed destination cancels this shortcut. Later retries never
resume it. Clipboard generation is captured at the shortcut, before waiting.
Sampling runs outside the tap. A failed sample has up to five delayed retries
(60, 180, 400, 900 and 2000 ms between attempts). New generations cancel old
retries. Failed verification discards the old destination. A recovered field
is eligible only for a new shortcut. No fallback to a container or PID alone
is allowed.
Missing, delayed or coalesced notifications and reused AX objects can obscure
changes. A single ticket allows four seconds for inspection and twenty for a
decision. Further shortcuts while busy are suppressed. Replay requires another
AX check and comparison of the pasteboard generation and transient digest.
A targeted key pair uses a one-use marker checked against source PID, pending
transaction, focus generation, clipboard version and a 300 ms deadline.
A marker is not authentication. See Apple's [postToPid](https://developer.apple.com/documentation/coregraphics/cgevent/posttopid(_:))
and [changeCount](https://developer.apple.com/documentation/appkit/nspasteboard/changecount).
Ownership changes do not cover every change a provider can make. Posting does
not reserve a field or clipboard version through the target's eventual read.
A request can be lost, redirected within the app or consume new data.
Redacted copy checks the clipboard before clearing it. The check, clear
and write are separate operations. Cancellation cannot recall a posted key.
A blocked count records a denied detected transaction, never proof of delivery.

A disabled tap or revoked permission can allow events through. macOS
disables a tap after a slow callback, sometimes without notifying it. A
disable notice re-enables every tap at once. A health check every five
seconds re-enables taps it finds off, reinstalls them when that fails, and
retries after lost permissions return. A pending paste is cancelled on
every restart. Restarts are counted in the menu. Until the next check, a
⌘V in an app whose process tap was disabled meets the session tap, which
holds it unverified; if the session tap itself was disabled without notice,
a paste in that window is unchecked.
While any app holds secure input (a password field, or Secure Keyboard
Entry in Terminal), macOS withholds keystrokes from event taps. In a
synthetic test, a ⌘V reached the receiver unchecked while another process
held secure input. SafeEye cannot prevent this. It checks
`IsSecureEventInputEnabled` every five seconds and on clicks in selected
apps, shows "Secure input hides ⌘V" and tells the user once per episode
when a selected app is frontmost. It cannot reliably name the app holding
secure input. A running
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
