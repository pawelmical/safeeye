import AppKit

@main
struct DestinationChecks {
    @MainActor static func main() async {
        for role in ["AXGroup","AXWebArea","AXWindow","AXButton",""] {
            precondition(!DestinationSnapshot.accepts(role:role,sameWindow:true),role)
        }
        precondition(!DestinationSnapshot.accepts(role:kAXTextFieldRole,sameWindow:false))
        precondition(DestinationSnapshot.accepts(role:kAXTextFieldRole,sameWindow:true))
        precondition(DestinationSnapshot.accepts(role:kAXTextAreaRole,sameWindow:true))
        print("PASS AX container refusal, wrong window, text field and text area")
        let chat = "com.openai.codex"
        precondition(DestinationWatch.needsEnhancedUI(bundle:chat,focusError:.noValue,attempted:false))
        precondition(!DestinationWatch.needsEnhancedUI(bundle:chat,focusError:.noValue,attempted:true))
        for error: AXError? in [nil,.cannotComplete,.apiDisabled,.attributeUnsupported,.invalidUIElement] {
            precondition(!DestinationWatch.needsEnhancedUI(bundle:chat,focusError:error,attempted:false))
        }
        for bundle in ["com.openai.chat", "com.anthropic.claudefordesktop", nil] {
            precondition(!DestinationWatch.needsEnhancedUI(bundle:bundle,focusError:.noValue,attempted:false))
        }
        print("PASS enhanced UI request limited to missing ChatGPT focus once per attachment")
        precondition(DestinationWatch.retryAccessibilityRead(.cannotComplete))
        precondition(DestinationWatch.retryAccessibilityRead(.noValue))
        precondition(!DestinationWatch.retryAccessibilityRead(.attributeUnsupported))
        precondition(!DestinationWatch.retryAccessibilityRead(.apiDisabled))
        let watch = DestinationWatch()
        var calls = 0
        var invalidations = 0
        watch.invalidate = { invalidations += 1 }
        let app = NSRunningApplication.current
        let stub = AXUIElementCreateApplication(app.processIdentifier)
        let sample: @MainActor (UInt64) -> DestinationSnapshot? = { generation in
            calls += 1
            guard calls > 1 else { return nil }
            return DestinationSnapshot(app:app,pid:app.processIdentifier,bundle:"fixture",
                url:URL(fileURLWithPath:"/"),window:stub,field:stub,epoch:generation)
        }
        watch.refresh(sample)
        let deadline = ContinuousClock.now + .seconds(1)
        while watch.snapshot == nil && ContinuousClock.now < deadline {
            try? await Task.sleep(for:.milliseconds(10))
        }
        guard watch.snapshot?.epoch == watch.epoch, calls == 2, invalidations == 1 else {
            print("FAIL transient AX noValue did not recover · samples",calls)
            exit(1)
        }
        print("PASS temporary AX failure recovers without another notification")

        var staleCalls = 0
        watch.refresh { _ in staleCalls += 1; return nil }
        precondition(watch.snapshot == nil)
        let until = ContinuousClock.now + .seconds(1)
        while staleCalls == 0 && ContinuousClock.now < until { await Task.yield() }
        precondition(staleCalls == 1)
        watch.refresh(sample)
        let next = watch.epoch
        try? await Task.sleep(for:.milliseconds(120))
        precondition(staleCalls == 1 && watch.snapshot?.epoch == next && calls == 3)
        print("PASS focus change cancels old retry and successful sample stops recovery")

        let clicks = DestinationWatch()
        let clickSample: @MainActor (UInt64) -> DestinationSnapshot? = { generation in
            DestinationSnapshot(app:app,pid:app.processIdentifier,bundle:"fixture",
                url:URL(fileURLWithPath:"/"),window:stub,field:stub,epoch:generation)
        }
        clicks.refresh(clickSample)
        _ = await clicks.firstSample?.value
        clicks.refresh(afterClick:true,clickSample)
        guard let click = clicks.clickCheck, clicks.snapshot == nil else {
            print("FAIL quick paste has no same-field check"); exit(1)
        }
        _ = await click.first.value
        precondition(click.matches(clicks.snapshot))
        clicks.refresh(afterClick:true) { generation in
            DestinationSnapshot(app:app,pid:app.processIdentifier,bundle:"fixture",
                url:URL(fileURLWithPath:"/"),window:stub,field:AXUIElementCreateSystemWide(),epoch:generation)
        }
        let moved = clicks.clickCheck!
        _ = await moved.first.value
        precondition(!moved.matches(clicks.snapshot))
        clicks.refresh(afterClick:true) { _ in nil }
        let missing = clicks.clickCheck!
        _ = await missing.first.value
        precondition(!missing.matches(clicks.snapshot) && clicks.clickCheck == nil)
        clicks.refresh(clickSample)
        _ = await clicks.firstSample?.value
        precondition(!click.matches(clicks.snapshot))
        clicks.refresh(afterClick:true,clickSample)
        let interrupted = clicks.clickCheck!
        clicks.reset()
        _ = await interrupted.first.value
        precondition(clicks.clickCheck == nil && !interrupted.matches(clicks.snapshot))
        print("PASS quick click requires same field, generation and successful first read")
        let old = watch.snapshot!
        // A missing AX field must discard the cached destination even if no
        // FocusedUIElementChanged notification was received.
        let confirmed = watch.confirm(old)
        guard !confirmed, watch.snapshot == nil, watch.epoch != old.epoch else {
            print("FAIL stale focus is reused after failed verification")
            exit(1)
        }
        print("PASS failed verification clears cached field")

        watch.refresh(sample)
        watch.reset()
        await Task.yield()
        precondition(watch.snapshot == nil && calls == 3)
        watch.refresh { generation in
            watch.reset() // Simulate invalidation during a synchronous AX read.
            return sample(generation)
        }
        let limit = ContinuousClock.now + .seconds(1)
        while calls < 4 && ContinuousClock.now < limit { await Task.yield() }
        precondition(calls == 4 && watch.snapshot == nil)
        print("PASS reset before and during a sample prevents stale publication")
    }
}
