@main
struct HealthChecks {
    actor Counter {
        var calls = 0
        func invoked() -> Bool { calls += 1; return true }
    }
    static func main() async {
        for (enabled,live,scope,verified,want) in [
            (false,false,true,true,GuardStatus.paused),
            (true,false,true,true,.unavailable),
            (true,true,false,true,.outside),
            (true,true,true,false,.unverified),
            (true,true,true,true,.ready)
        ] {
            precondition(GuardStatus.resolve(enabled:enabled,live:live,selected:scope,verified:verified) == want)
        }
        precondition(GuardStatus.resolve(enabled:true,live:true,selected:true,secureInput:true,verified:true) == .secureInput)
        precondition(GuardStatus.resolve(enabled:true,live:true,selected:false,secureInput:true,verified:true) == .outside)
        precondition(GuardStatus.resolve(enabled:true,live:false,selected:true,secureInput:true,verified:true) == .unavailable)
        precondition(GuardStatus.resolve(enabled:false,live:false,selected:true,secureInput:true,verified:true) == .paused)
        precondition(GuardStatus.unavailable.unprotected && GuardStatus.secureInput.unprotected
                     && !GuardStatus.ready.unprotected && !GuardStatus.paused.unprotected)
        print("PASS five live guard states and secure input")
        // enabled, suspended, authorized, active, live, endpoint, retry → action
        for (enabled,suspended,authorized,active,live,endpoint,retry,want) in [
            (true,false,true,true,true,true,false,TapRecovery.Action.none),
            (true,false,true,true,true,nil,false,.none),
            (true,false,true,true,false,true,false,.reenable),
            (true,false,true,true,true,false,false,.reenable),
            (true,false,false,true,true,true,false,.stop),
            (true,false,false,false,false,nil,true,.none),
            (true,false,true,false,false,nil,true,.reinstall),
            (true,false,true,false,false,nil,false,.none),
            (false,false,true,true,false,false,true,.none),
            (true,true,true,true,false,false,true,.none)
        ] as [(Bool,Bool,Bool,Bool,Bool,Bool?,Bool,TapRecovery.Action)] {
            precondition(TapRecovery.check(enabled:enabled,suspended:suspended,authorized:authorized,active:active,
                                           live:live,endpointLive:endpoint,retry:retry) == want)
        }
        print("PASS 10 tap recovery decisions")
        precondition(FocusRecovery.delay(at:0,sameProcess:true,pending:false) != nil)
        precondition(FocusRecovery.delay(at:3,sameProcess:true,pending:false) == nil)
        precondition(FocusRecovery.delay(at:0,sameProcess:false,pending:false) == nil)
        precondition(FocusRecovery.delay(at:0,sameProcess:true,pending:true) == nil)
        let c = Counter()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let input = Finding(verdict:.review,category:"Test",method:"Test",context:.configuration)
            _ = await Intelligence.refine(input,enabled:true) { _ in await c.invoked() }
        }
        await task.value
        try? await Task.sleep(for:.milliseconds(50))
        let calls = await c.calls
        print("Classifier invocations after pre-cancel",calls)
        if calls != 0 { fatalError("cancelled inference started") }
        var outcome = PasteOutcome()
        let hit = Finding(verdict:.block,category:"Synthetic",method:"Test")
        outcome.hold(hit)
        precondition(outcome.end(released:true) == nil,"Allow once counted")
        outcome.hold(hit)
        precondition(outcome.end(released:false) == hit.category,"cancel not counted")
        precondition(outcome.end(released:false) == nil,"double cancellation")
        outcome.hold(Finding(verdict:.review,category:"Unknown",method:"Test"))
        precondition(outcome.end(released:false) == nil,"review counted")
        print("PASS cancelled AI and outcome accounting")
    }
}
