import ApplicationServices
import Foundation

@main
struct CompatibilityChecks {
    static func main() {
        var requests = [String]()
        let scoped = AppAccess(scoped:true, global:{ true }, target:{ id in
            requests.append(id)
            return id == "allowed"
        })
        precondition(scoped.allows("allowed") && !scoped.allows("denied"))
        precondition(!scoped.allows(nil) && !scoped.allows(""))
        precondition(scoped.allows("allowed") && requests == ["allowed","denied","allowed"])
        let legacy = AppAccess(scoped:false, global:{ false }, target:{ _ in fatalError() })
        precondition(!legacy.allows("allowed"))
        let initial = SystemCheck(previous:nil,current:"27.3")
        precondition(initial.changed && !SystemCheck(previous:"27.3",current:"27.3").changed)
        precondition(SystemCheck(previous:"27.2",current:"27.3").changed)
        precondition(GuardStatus.resolve(enabled:true,live:true,selected:true,verified:true,
                                         targetAllowed:false) == .permission)
        precondition(GuardStatus.resolve(enabled:true,live:true,selected:true,secureInput:true,
                                         verified:true,targetAllowed:false) == .secureInput)
        print("PASS per-app access, legacy trust, fresh queries, status and version change")
    }
}
