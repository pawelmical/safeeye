@main
struct TransactionChecks {
    static func main() {
        let start = ContinuousClock.now
        var count = 0
        func test(_ name: String, _ body: (inout PastePolicy,UInt64) -> Bool) {
            var p = PastePolicy()
            let id = p.begin(repeated:false,epoch:1,now:start)!
            precondition(body(&p,id),name)
            count += 1
        }
        test("rapid paste") { p,_ in p.begin(repeated:false) == nil }
        test("repeat key") { p,_ in p.cancel(); return p.begin(repeated:true) == nil }
        test("stale result") { p,id in p.cancel(); _ = p.begin(repeated:false); return !p.advance(id,.inspecting,epoch:1) }
        test("A B A") { p,id in !p.advance(id,.inspecting,epoch:3) }
        test("capture expired") { p,id in !p.advance(id,.inspecting,epoch:1,now:start + .seconds(5)) }
        test("cannot skip scan") { p,id in !p.advance(id,.validating,epoch:1) }
        test("cancel paste") { p,id in p.cancel(); return !p.advance(id,.inspecting,epoch:1) }
        test("analysis timeout") { p,id in p.advance(id,.inspecting,epoch:1) && !p.advance(id,.validating,epoch:1,now:start + .seconds(6)) }
        func alert(_ p: inout PastePolicy,_ id:UInt64) -> Bool {
            p.advance(id,.inspecting,epoch:1) && p.advance(id,.awaitingDecision,epoch:1)
        }
        test("decision timeout") { p,id in alert(&p,id) && !p.advance(id,.validating,epoch:1,now:start + .seconds(30)) }
        test("allow once") { p,id in alert(&p,id) && p.advance(id,.validating,epoch:1) && !p.advance(id,.validating,epoch:1) }
        test("copy redacted terminal") { p,id in alert(&p,id) && p.advance(id,.validating,epoch:1) && p.advance(id,.finished,epoch:1) && !p.advance(id,.replaying,epoch:1) }
        test("focus after decision") { p,id in alert(&p,id) && !p.advance(id,.validating,epoch:2) }
        func replace(_ p: inout PastePolicy,_ id:UInt64) -> Bool {
            alert(&p,id) && p.advance(id,.validating,epoch:1) && p.advance(id,.replacingPlain,epoch:1)
        }
        test("plain continuation needs a decision") { p,id in
            p.advance(id,.inspecting,epoch:1) && p.advance(id,.validating,epoch:1) && !p.advance(id,.replacingPlain,epoch:1)
        }
        test("plain preference authorizes one replacement only") { p,id in
            p.advance(id,.inspecting,epoch:1) && p.validatePlainFallback(id,epoch:1)
                && p.advance(id,.replacingPlain,epoch:1) && !p.validatePlainFallback(id,epoch:1)
                && p.advance(id,.validating,epoch:1) && !p.advance(id,.replacingPlain,epoch:1)
        }
        test("plain preference refuses stale focus") { p,id in
            p.advance(id,.inspecting,epoch:1) && !p.validatePlainFallback(id,epoch:2)
        }
        test("plain preference cannot bypass cancellation") { p,id in
            _ = p.advance(id,.inspecting,epoch:1)
            p.cancel()
            return !p.validatePlainFallback(id,epoch:1)
        }
        test("replacement revalidates") { p,id in replace(&p,id) && !p.advance(id,.replaying,epoch:1) }
        test("replacement stale focus") { p,id in replace(&p,id) && !p.advance(id,.validating,epoch:2) }
        test("replacement expires") { p,id in replace(&p,id) && !p.advance(id,.validating,epoch:1,now:start + .seconds(25)) }
        test("plain only once") { p,id in
            replace(&p,id) && p.advance(id,.validating,epoch:1) && !p.advance(id,.replacingPlain,epoch:1)
                && p.advance(id,.replaying,epoch:1) && p.consume(id,epoch:1,expected:2,tag:2,sameVersion:true)
                && !p.consume(id,epoch:1,expected:2,tag:2,sameVersion:true)
        }
        test("ordinary single replay") { p,id in p.advance(id,.inspecting,epoch:1) && p.advance(id,.validating,epoch:1) && p.advance(id,.replaying,epoch:1) && p.advance(id,.finished,epoch:1) && !p.advance(id,.finished,epoch:1) }
        test("scan cannot replay") { p,id in p.advance(id,.inspecting,epoch:1) && !p.advance(id,.replaying,epoch:1) }
        for (index,name) in ["process restart","window","field","clipboard","trust","tap disabled"].enumerated() {
            test(name) { p,id in !p.valid(id,sameProcess:index != 0,sameWindow:index != 1,sameFocus:index != 2,sameClipboard:index != 3,trusted:index != 4,tapEnabled:index != 5) }
        }
        test("out of scope") { _,_ in PastePolicy.route(id:"other",selected:["guarded"],matches:true) == .pass }
        test("selected") { _,_ in PastePolicy.route(id:"guarded",selected:["guarded"],matches:true) == .inspect }
        test("unknown bundle") { _,_ in PastePolicy.route(id:nil,selected:["guarded"],matches:true) == .drop }
        test("PID mismatch") { _,_ in PastePolicy.route(id:"other",selected:["guarded"],matches:false) == .drop }
        test("direct event background target") { _,_ in PastePolicy.route(id:"guarded",selected:["guarded"],matches:false) == .drop }
        for (name,tag,version) in [("wrong tag",2,3),("replaced clipboard",1,4),("own replay",1,3)] {
            test(name) { p,id in
                guard p.advance(id,.inspecting,epoch:1), p.advance(id,.validating,epoch:1), p.advance(id,.replaying,epoch:1) else { return false }
                return p.consume(id,epoch:1,expected:1,tag:Int64(tag),sameVersion:version == 3) == (tag == 1 && version == 3)
            }
        }
        print("PASS",count,"transaction scenarios")
    }
}
