# macOS 27.3 verification — 21 December 2026

macOS 27.3 (26C62), arm64, Xcode 27.3 (27C47), SDK 27.3, Swift 6.4.4.
Working tree based on 234449e. The local compatibility script passed Stage A
(501 scanner cases, 369 everyday cases, 36 transactions, permission and
version checks), both builds and strict signature checks for both targets.

The signed diagnostic confirmed global trust, event posting and per-target
access for ChatGPT and Claude. Safari, Terminal and SystemUIServer were not
selected. The expanded system indicator showed those entries under SafeEye
alongside keyboard and mouse access. The running older Release and another
computer-control client precluded isolated attribution. Presence in that menu
does not establish clipboard access. The diagnostic confirmed both tap types
could be created. Twenty temporary session tap setups without recording input
took about 0.14 ms median and 0.16 ms p95. This excludes activation notification
latency. It does not show that enabling interception on demand is gap-free.
Continuous interception remains enabled.

Before the final startup-check adjustment, the receiver-only Debug build
delivered the fabricated negative control unguarded. With protection the
receiver confirmed two mixed 100/100 series with no duplicate or unexpected
edits (median/p95 43.37/53.17 and 43.81/58.86 ms). Between them a synthetic
credential was held, Cancel was pressed via AXPress and no edit occurred
for 22 seconds. These were process-directed shortcuts. The final startup
change skips the OS marker for diagnostic runs and defers the first check
until protection is enabled. The final build passed the local script.

Open checks include isolated indicator timing, first physical shortcut on
activation, live grant/revoke with partial permission, an actual OS transition
with the new code, legacy macOS, sleep/wake, and edits in external clients.
