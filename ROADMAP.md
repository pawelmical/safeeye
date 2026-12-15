# SafeEye roadmap

## v0.1.0 Personal MVP

0. Inspect repository, macOS, SDK, permissions and Apple APIs.
1. Prototype verified by operator — repeat Command-V interception with a separate local
   receiver. Require a delivered ordinary control, zero secret deliveries,
   a corresponding block and another successful ordinary control.
2. SafeEyeCore — provider patterns (including Pushover), credential context,
   Shannon entropy as supporting evidence, CryptoKit HMAC-SHA256 with a
   Keychain key and bounded embedded matching. Allow, review or block.
3. Foundation Models — optional, bounded anonymized context for ambiguity,
   structured output, no tools. Timeout or failure retains review. Never
   override deterministic blocks.
4. Native MenuBarExtra, health, pause, metadata counters, settings, protected
   secrets, SMAppService and cancel / allow once / copy redacted alert.
5. Configurable applications. Verify ChatGPT, Claude, Codex, Terminal, iTerm2,
   Safari and Chrome independently where available.
6. Unit and integration tests, race tests, repeatable benchmarks and Instruments.
   Targets only: near-zero idle CPU, under 40 MB without inference, under 5 ms
   for 10 KB deterministic analysis. Document measured scope and limitations.

## v0.2.0 Agent Protection

Claude Code and Codex hooks after verified Paste Guard, safe installer and
uninstaller, integration tests.

## v0.3.0 Public Alpha

Security review, benchmarks, GitHub Actions, DMG, GitHub Releases, bug report
templates, private vulnerability reporting and documentation.

## v0.4.0 Community Release

Browser extension, community feedback, promotional video and optional static
website at safeeye.pl.
