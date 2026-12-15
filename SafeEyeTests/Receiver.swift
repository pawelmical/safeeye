import AppKit

enum Fixture {
    static let ordinary = "Hello from SafeEye 🧪"
    static let marker = "pushover_token=" + String(repeating: "aB3", count: 10)
    static let secret = "first line\n" + marker + "\nlast line"
}

@MainActor
final class Receiver: NSObject {
    private var window: NSWindow!
    private let result = NSTextField(labelWithString: "Received · ordinary 0 · secret 0 · other 0")
    private var ordinary = 0
    private var secrets = 0
    private var other = 0
    private var monitor: Any?

    override init() {
        super.init()
        window = makeProbePanel("SafeEye · Local receiver", [
            NSTextField(labelWithString: "Each button replaces the clipboard. Then press ⌘V."),
            NSButton(title: "Copy ordinary fixture", target: self, action: #selector(copyOrdinary)),
            NSButton(title: "Copy synthetic secret", target: self, action: #selector(copySecret)),
            result
        ])
        window.setFrameOrigin(NSPoint(x: window.frame.minX, y: max(0, window.frame.minY - 240)))
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window, event.keyCode == 9,
                  event.modifierFlags.contains(.command) else { return event }
            let value = NSPasteboard.general.string(forType: .string) ?? ""
            if value.contains(Fixture.marker) { self.secrets += 1 }
            else if value == Fixture.ordinary { self.ordinary += 1 }
            else { self.other += 1 }
            if CommandLine.arguments.contains("--report-delivery") {
                let event: DeliveryCheck.Event = value == Fixture.ordinary ? .ordinary : .unexpected
                try? FileHandle.standardOutput.write(contentsOf: Data([event.rawValue]))
            }
            self.result.stringValue = "Received · ordinary \(self.ordinary) · secret \(self.secrets) · other \(self.other)"
            return nil
        }
        if CommandLine.arguments.contains("--report-delivery") {
            try? FileHandle.standardOutput.write(contentsOf: Data([0]))
        }
    }

    @objc private func copyOrdinary() { write(Fixture.ordinary) }
    @objc private func copySecret() { write(Fixture.secret) }
    private func write(_ value: String) {
        NSPasteboard.general.clearContents()
        if !NSPasteboard.general.setString(value, forType: .string) {
            result.stringValue = "Copy failed · restart test"
        }
    }
}
