import AppKit

@MainActor
func makeProbePanel(_ title: String, _ views: [NSView]) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 220),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = title
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.spacing = 12
    stack.frame = window.contentView!.bounds
    stack.autoresizingMask = [.width, .height]
    window.contentView?.addSubview(stack)
    window.center()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    return window
}

@MainActor
final class Probe: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var receiver: Receiver?
    private let guardTap = PasteGuard()
    private var child: Process?
    private let sequence = NSTextField(labelWithString: "Receiver sequence · 0 of 3")
    private var check = DeliveryCheck()
    private var reports: Pipe?
    private let readiness = NSTextField(labelWithString: "Receiver not running")
    private var ready = false

    private func record(_ event: DeliveryCheck.Event) {
        check.record(event)
        sequence.stringValue = check.summary
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--receiver") {
            receiver = Receiver()
            return
        }
        let retry = NSButton(title: "Request access and start receiver", target: self, action: #selector(retryAccess))
        window = makeProbePanel("SafeEye · Technical probe", [
            NSTextField(labelWithString: "Only the test receiver is in scope."),
            guardTap.status, readiness, guardTap.counts, sequence, retry
        ])
        start()
    }

    @objc private func retryAccess() {
        guardTap.requestAccess()
        start()
    }

    private func start() {
        guardTap.probe = true
        guard guardTap.install() else { return }
        if let child, child.isRunning {
            NSRunningApplication(processIdentifier: child.processIdentifier)?.activate()
            return
        }
        check = DeliveryCheck()
        sequence.stringValue = check.summary
        ready = false
        readiness.stringValue = "Starting receiver…"
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--receiver", "--report-delivery"]
        let pipe = Pipe()
        reports = pipe
        process.standardOutput = pipe
        guardTap.onBlock = { [weak self] in self?.record(.blocked) }
        pipe.fileHandleForReading.readabilityHandler = { [weak self, weak process] handle in
            let bytes = handle.availableData
            if bytes.isEmpty { handle.readabilityHandler = nil }
            Task { @MainActor in
                guard let self, let process, self.child === process else { return }
                if bytes.isEmpty {
                    self.ready = false
                    self.readiness.stringValue = "Receiver stopped · restart required"
                    self.guardTap.receiver = nil
                    return
                }
                for byte in bytes {
                    if byte == 0 && !self.ready {
                        self.ready = true
                        self.readiness.stringValue = "Receiver ready"
                        if CommandLine.arguments.contains("--synthetic-check") { self.runCheck(process) }
                    } else {
                        self.record(byte == DeliveryCheck.Event.ordinary.rawValue ? .ordinary : .unexpected)
                    }
                }
            }
        }
        do {
            try process.run()
            child = process
            guardTap.receiver = process
            try? pipe.fileHandleForWriting.close()
        } catch {
            readiness.stringValue = "Unavailable · receiver failed to start"
        }
    }

    // Explicit, local integration mode only. No shortcut is posted without
    // a ready, focused child and the active tap. Stop on any unexpected outcome.
    private func runCheck(_ process: Process) {
        Task {
            for (index, value) in [Fixture.ordinary, Fixture.secret, Fixture.ordinary].enumerated() {
                try? await Task.sleep(for: .milliseconds(700))
                guard ready, child === process, check.progress == index, !check.failed,
                      guardTap.sendTestShortcut(to: process, fixture: value) else {
                    readiness.stringValue = "Test stopped · verify focus, access and counts"
                    return
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        if let child, child.isRunning { child.terminate() }
    }
}

if CommandLine.arguments.contains("--probe") || CommandLine.arguments.contains("--receiver") {
    let app = NSApplication.shared
    let probe = Probe()
    app.delegate = probe
    withExtendedLifetime(probe) { app.run() }
} else {
    SafeEyeMenu.main()
}
