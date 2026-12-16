import AppKit

@main
struct DestinationChecks {
    @MainActor static func main() {
        for role in ["AXGroup","AXWebArea","AXWindow","AXButton",""] {
            precondition(!DestinationSnapshot.accepts(role:role,sameWindow:true),role)
        }
        precondition(!DestinationSnapshot.accepts(role:kAXTextFieldRole,sameWindow:false))
        precondition(DestinationSnapshot.accepts(role:kAXTextFieldRole,sameWindow:true))
        precondition(DestinationSnapshot.accepts(role:kAXTextAreaRole,sameWindow:true))
        print("PASS AX container refusal, wrong window, text field and text area")
    }
}
