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
    }
}
