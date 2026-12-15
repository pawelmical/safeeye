# SafeEye engineering rules

Read existing files and check git status first. Work only inside SafeEye.
No commits, publishing, installs or global configuration changes without explicit approval.
Keep the founder informed of evidence, decisions and blockers.

Build a free MIT macOS 26+ arm64 utility in Swift 6 with English UI.
Use native frameworks and keep detection independently testable.
No accounts, telemetry, network calls, cloud fallback, clipboard polling, traffic
inspection or certificates. Never persist raw secrets or log clipboard or prompt
contents. Test only with fabricated credentials. Use only nonsensitive counters.
Keep event callbacks short. Suppress before analysis, cancel stale work, verify
destination, focus, clipboard generation, authorization and tap health before
replay. Surface failures. Never claim coverage from an alert or a mock.

Follow ROADMAP.md in order. Build after each significant step. Stop before
stage 2 until a real macOS receiver proves ordinary delivery and secret
suppression. Never treat missing system consent as a passed test. Do not
implement later releases during MVP development.
