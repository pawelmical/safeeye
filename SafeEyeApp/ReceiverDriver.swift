#if DEBUG
import AppKit
import ApplicationServices

// Separate, explicitly launched Debug process. No scanner, guard or clipboard content read.
// Read the receiver status and test warning buttons. Never query a text input value.
@MainActor
enum ReceiverDriver {
    static func run() {
        let negative = CommandLine.arguments.contains("--expect-delivery")
        // One ordinary fixture delivered as the original, without a warning or a new generation.
        let ordinary = CommandLine.arguments.contains("--expect-ordinary")
        let plain = CommandLine.arguments.contains("--check-plain")
        let sensitive = CommandLine.arguments.contains("--check-sensitive")
        let once = CommandLine.arguments.contains("--check-once")
        let cancel = CommandLine.arguments.contains("--check-cancel")
        let hold = negative || ordinary || plain || once || sensitive || cancel || CommandLine.arguments.contains("--check-hold")
        let initial = sensitive ? "Ready for sensitive continuation" :
            plain ? "Ready for plain continuation" : hold ? "Ready for hold" : "Ready for shortcut 1 of 100"
        let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("SafeEyeReceiver.app")
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess(),
              let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "pl.safeeye.receiver",
              app.bundleURL?.standardizedFileURL.path == path.standardizedFileURL.path,
              let before = DestinationSnapshot.sample(app,epoch:0) else { return result("Unavailable") }
        func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var output: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element,key as CFString,&output) == .success else { return nil }
            return output
        }
        guard attribute(before.field,kAXRoleAttribute) as? String == kAXTextFieldRole,
              attribute(before.window,kAXTitleAttribute) as? String == "Receiver A" else {
            return result("Wrong receiver window or field")
        }
        func readyLabel() -> AXUIElement? {
            let deadline = ContinuousClock.now + .seconds(3)
            let prefix = "Ordinary 0 · Secret 0 · Other 0 · Duplicates 0\n" + initial + " · generation "
            while before.current && ContinuousClock.now < deadline {
                if let elements = attribute(before.window,kAXChildrenAttribute) as? [AXUIElement],
                   let label = elements.first(where: {
                       attribute($0,kAXRoleAttribute) as? String == kAXStaticTextRole &&
                       (attribute($0,kAXValueAttribute) as? String)?.hasPrefix(prefix) == true
                   }) { return label }
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))
            }
            return nil
        }
        guard let label = readyLabel() else { return result("Receiver not armed") }
        // Optional UI integration check. AXPress goes through the real panel,
        // never the transaction callback. Restrict it to a sibling Debug build
        // and a still-armed, frontmost fixture in the same generation.
        func pressWarning(_ pid: pid_t, generation: Int, status: String) -> Bool {
            guard let guardApp = NSRunningApplication(processIdentifier:pid),
                  guardApp.bundleURL?.standardizedFileURL.path == Bundle.main.bundleURL.standardizedFileURL.path,
                  pid != getpid() else { return false }
            let root = AXUIElementCreateApplication(pid)
            let title = sensitive ? "Paste Sensitive Text Once" : cancel ? "Cancel" : plain ? "Continue as Plain Text" : "Continue Once"
            let limit = ContinuousClock.now + .seconds(3)
            var sawWindow = false, sawTarget = false, sawButton = false
            while before.current && !guardApp.isTerminated && ContinuousClock.now < limit {
                let windows = attribute(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
                for window in windows where attribute(window,kAXTitleAttribute) as? String == "SafeEye" {
                    sawWindow = true
                    var queue = [window]
                    var button: AXUIElement?
                    var destination = false
                    for _ in 0..<64 {
                        guard let item = queue.popLast() else { break }
                        let role = attribute(item,kAXRoleAttribute) as? String
                        if role == kAXStaticTextRole,
                           (attribute(item,kAXValueAttribute) as? String)?.hasSuffix(" · SafeEyeReceiver") == true {
                            destination = true
                        }
                        if role == kAXButtonRole, attribute(item,kAXTitleAttribute) as? String == title ||
                            attribute(item,kAXDescriptionAttribute) as? String == title {
                            button = item
                        }
                        queue += attribute(item,kAXChildrenAttribute) as? [AXUIElement] ?? []
                    }
                    sawTarget = sawTarget || destination
                    sawButton = sawButton || button != nil
                    if destination, let button {
                        guard before.matches(0), attribute(label,kAXValueAttribute) as? String == status,
                              generation == NSPasteboard.general.changeCount else { return false }
                        return AXUIElementPerformAction(button,kAXPressAction as CFString) == .success
                    }
                }
                RunLoop.main.run(until: Date(timeIntervalSinceNow:0.03))
            }
            result("Warning unavailable · window \(sawWindow) destination \(sawTarget) button \(sawButton)")
            return false
        }
        var sent = DispatchTime.now().uptimeNanoseconds
        var latency = [Double]()
        for index in 0...100 {
            let deadline = ContinuousClock.now + .seconds(3)
            let prefix = "Ordinary \(index) · Secret 0 · Other 0 · Duplicates 0\n"
            let expected = prefix + (hold ? initial : index == 100 ? "100 confirmed" : "Ready for shortcut \(index+1) of 100")
            var generation: Int?
            while true {
                guard before.current, let value = attribute(label,kAXValueAttribute) as? String else {
                    return result("Lost target after \(index) requests")
                }
                if value.hasPrefix(expected) {
                    generation = Int(value.components(separatedBy:" · generation ").last ?? "")
                    break
                }
                guard ContinuousClock.now < deadline else { return result("Timeout after \(index) requests") }
                RunLoop.main.run(until: Date(timeIntervalSinceNow:0.005))
            }
            if index > 0 { latency.append(Double(DispatchTime.now().uptimeNanoseconds - sent) / 1e6) }
            if index == 100 {
                let t = latency.sorted()
                return result(String(format:"100 confirmed · median %.2f ms · p95 %.2f ms",(t[49]+t[50])/2,t[94]))
            }
            // Pace the workload. Only an observed control change advances the test.
            RunLoop.main.run(until: Date(timeIntervalSinceNow:0.1))
            guard let down = CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:true),
                  let up = CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:false),
                  before.matches(0), before.current, let generation, generation == NSPasteboard.general.changeCount else { return result("Focus or clipboard changed after \(index) requests") }
            sent = DispatchTime.now().uptimeNanoseconds
            for event in [down,up] {
                event.flags = .maskCommand
                event.postToPid(before.pid)
            }
            if hold {
                if let index = CommandLine.arguments.firstIndex(of:"--exercise-warning") {
                    guard !negative, !ordinary, once || plain || sensitive || cancel, index+1 < CommandLine.arguments.count,
                          let pid = pid_t(CommandLine.arguments[index+1]),
                          pressWarning(pid,generation:generation,status:expected+" · generation "+String(generation))
                    else { return result("Test warning unavailable") }
                }
                if negative || ordinary || once || plain || sensitive {
                    let until = ContinuousClock.now + .seconds(negative || ordinary ? 3 : 22)
                    let counts = plain || ordinary ? "Ordinary 1 · Secret 0" : "Ordinary 0 · Secret 1"
                    while ContinuousClock.now < until {
                        guard before.current, let value = attribute(label,kAXValueAttribute) as? String else {
                            return result("Control interrupted")
                        }
                        if value == counts + " · Other 0 · Duplicates 0\nControl changed" {
                            guard before.matches(0), (plain || sensitive) == (generation != NSPasteboard.general.changeCount)
                            else { return result("Control generation or focus mismatch") }
                            return result(negative ? "Negative control confirmed" : "Delivery confirmed · verify guard decision separately")
                        }
                        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))
                    }
                    return result("Control timeout")
                }
                let until = ContinuousClock.now + .seconds(22)
                while ContinuousClock.now < until {
                    // No further events. Observe the original receiver even after focus loss.
                    guard !app.isTerminated, let value = attribute(label,kAXValueAttribute) as? String,
                          value == expected + " · generation " + String(generation),
                          generation == NSPasteboard.general.changeCount else {
                        return result("Hold interrupted or control changed")
                    }
                    RunLoop.main.run(until: Date(timeIntervalSinceNow:0.1))
                }
                return result("No change for 22s · check guard hold and timeout separately")
            }
        }
    }

    /// The only Debug output path for driver results and clipboard diagnosis.
    static func write(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    private static func result(_ message: String) {
        write(message)
        if !message.hasPrefix("100 confirmed") && !message.hasPrefix("No change for 22s")
            && message != "Negative control confirmed" && !message.hasPrefix("Delivery confirmed") { exit(1) }
    }
}
#endif
