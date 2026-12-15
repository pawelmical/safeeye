import AppKit
import ApplicationServices

@MainActor
final class PasteGuard: ObservableObject {
    static let shared = PasteGuard()
    static let defaults = ["com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop"]
    @Published private(set) var apps = UserDefaults.standard.stringArray(forKey: "apps") ?? defaults
    @Published private(set) var enabled = !UserDefaults.standard.bool(forKey: "paused")
    @Published private(set) var active = false
    @Published private(set) var message = "Waiting for access"
    @Published private(set) var scanned = 0
    @Published private(set) var blocked = 0
    @Published private(set) var last = "None"
    @Published private(set) var vault: Protected?
    @Published var ai = UserDefaults.standard.bool(forKey: "ai") {
        didSet { UserDefaults.standard.set(ai, forKey: "ai") }
    }
    private var day = Calendar.current.startOfDay(for: Date())
    private var port: CFMachPort?
    private var policy = PastePolicy()
    private let tag = Int64.random(in: 1...Int64.max)
    private let fixtureTag = Int64.random(in: Int64.min ... -1)
    private let warning = Warning()
    private var monitor: Timer?
    private var activation: NSObjectProtocol?
    var receiver: Process?
    var onBlock: (() -> Void)?
    var probe = false
    let status = NSTextField(labelWithString: "Unavailable")
    let counts = NSTextField(labelWithString: "Blocked 0")

    private var authorized: Bool { AXIsProcessTrusted() && CGPreflightPostEventAccess() }
    func requestAccess() {
        if !AXIsProcessTrusted() {
            // Verified SDK constant imported as mutable global under Swift 6.
            let key = "AXTrustedCheckOptionPrompt"
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        } else if !CGPreflightPostEventAccess() {
            _ = CGRequestPostEventAccess()
        }
    }
    private var live: Bool {
        guard let port else { return false }
        return CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port)
    }

    private func report(_ text: String) {
        message = text
        status.stringValue = text
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(!value, forKey: "paused")
        install()
    }

    func select(_ names: [String]) {
        apps = Array(Set(names)).sorted()
        UserDefaults.standard.set(apps, forKey: "apps")
        install()
    }

    func update(_ changed: Protected) throws {
        try changed.save()
        cancel()
        vault = changed
    }

    private func cancel() {
        policy.cancel()
        warning.dismiss()
    }

    private func stop(_ reason: String) {
        cancel()
        active = false
        if let port { CFMachPortInvalidate(port) }
        port = nil
        monitor?.invalidate()
        monitor = nil
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        report(reason)
    }

    private func refreshDay() {
        if !Calendar.current.isDateInToday(day) {
            scanned = 0
            blocked = 0
            day = Date()
        }
    }

    @discardableResult
    func install() -> Bool {
        stop("Paused")
        do { vault = try Protected.load() }
        catch { vault = nil; report("Keychain unavailable"); return false }
        guard enabled || probe else { return false }
        guard probe || !apps.isEmpty else { report("No apps selected"); return false }
        guard AXIsProcessTrusted() else { report("Accessibility denied"); return false }
        guard CGPreflightPostEventAccess() else { report("Event posting denied"); return false }
        let callback: CGEventTapCallBack = { _, type, event, context in
            // Synchronous borrowing on the main run loop only.
            nonisolated(unsafe) let borrowed = event
            nonisolated(unsafe) let pointer = context
            let suppress = MainActor.assumeIsolated {
                let owner = Unmanaged<PasteGuard>.fromOpaque(pointer!).takeUnretainedValue()
                return owner.suppress(type, borrowed)
            }
            return suppress ? nil : Unmanaged.passUnretained(event)
        }
        let mask: CGEventMask = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
            .reduce(0) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                options: .defaultTap, eventsOfInterest: mask, callback: callback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            report("Tap creation failed")
            return false
        }
        port = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        guard live else { stop("Tap disabled"); return false }
        active = true
        report("Tap enabled")
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancel() }
        }
        // No pasteboard access here. macOS can revoke trust without a tap callback.
        monitor = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshDay()
                if !self.authorized || !self.live { self.stop("Access lost · retry required") }
            }
        }
        monitor?.tolerance = 1
        return true
    }

    func sendTestShortcut(to process: Process, fixture: String) -> Bool {
        guard probe, process === receiver, process.isRunning, authorized, live,
              policy.pending == nil, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier == process.processIdentifier, let before = focus(app),
              fixture == Fixture.ordinary || fixture == Fixture.secret,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(fixture, forType: .string) else { return false }
        let version = board.changeCount
        guard board.string(forType: .string) == fixture, let now = focus(app),
              CFEqual(now.window, before.window), process.isRunning, live, authorized,
              NSWorkspace.shared.frontmostApplication == app, board.changeCount == version else { return false }
        down.flags = .maskCommand
        down.setIntegerValueField(.eventSourceUserData, value: fixtureTag)
        down.post(tap: .cghidEventTap)
        up.flags = .maskCommand
        up.postToPid(process.processIdentifier)
        return true
    }

    private func suppress(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stop("Tap disabled · retry required")
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == tag { return false }
        if event.getIntegerValueField(.eventSourceUserData) == fixtureTag {
            guard probe, let receiver, receiver.isRunning,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == receiver.processIdentifier
            else { return true }
        }
        guard type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == 9,
              event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]) == .maskCommand
        else {
            if policy.pending != nil && !warning.visible { cancel() }
            return false
        }
        guard let app = NSWorkspace.shared.frontmostApplication else { return !probe }
        let target = event.getIntegerValueField(.eventTargetUnixProcessID)
        if target > 0 && target != Int64(app.processIdentifier) {
            let destination = NSRunningApplication(processIdentifier: pid_t(clamping: target))
            return probe ? (target == Int64(receiver?.processIdentifier ?? -1) || app.processIdentifier == receiver?.processIdentifier) :
                (apps.contains(app.bundleIdentifier ?? "") || apps.contains(destination?.bundleIdentifier ?? ""))
        }
        if probe {
            guard let receiver, receiver.isRunning, app.processIdentifier == receiver.processIdentifier else { return false }
        } else if !apps.contains(app.bundleIdentifier ?? "") { return false }

        guard let ticket = policy.begin(repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        else { return true }
        let version = NSPasteboard.general.changeCount
        Task { await inspect(app, version, ticket) }
        return true
    }

    private struct Focus {
        let window: AXUIElement
        let field: AXUIElement
    }

    private func focus(_ app: NSRunningApplication) -> Focus? {
        guard !app.isTerminated, NSWorkspace.shared.frontmostApplication == app else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.08)
        func read(_ key: String) -> AXUIElement? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
        guard let window = read(kAXFocusedWindowAttribute),
              let field = probe ? window : read(kAXFocusedUIElementAttribute) else { return nil }
        return Focus(window: window, field: field)
    }

    private func inspect(_ app: NSRunningApplication, _ version: Int, _ ticket: UInt64) async {
        guard policy.pending == ticket else { return }
        guard let before = focus(app), let vault, live, authorized,
              NSPasteboard.general.changeCount == version,
              let text = NSPasteboard.general.string(forType: .string),
              NSPasteboard.general.changeCount == version else {
            cancel()
            report("Paste cancelled · cannot verify focus or text")
            return
        }
        let useAI = ai
        let test = probe
        let finding = await Task.detached {
            let initial = Scanner.scan(text, vault: vault)
            return await Intelligence.refine(initial, enabled: useAI)
        }.value
        guard policy.pending == ticket else { return }
        refreshDay()
        scanned += 1
        let finish: (Warning.Choice) -> Void = { [weak self] choice in
            self?.finish(choice, app, version, ticket, before, warningDecision: finding.verdict != .allow)
        }
        if finding.verdict == .allow {
            finish(test && text != Fixture.ordinary ? .cancel : .allow)
            return
        }
        last = finding.category
        report("Paste held · \(last)")
        if probe {
            blocked += 1
            counts.stringValue = "Blocked \(blocked)"
            if finding.category == "Pushover" { onBlock?() }
            finish(.cancel)
            return
        }
        blocked += 1
        warning.show(finding, app: app.localizedName ?? "Selected app", completion: finish)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            if self?.policy.pending == ticket { self?.cancel() }
        }
    }

    private func finish(_ choice: Warning.Choice, _ app: NSRunningApplication, _ version: Int,
                        _ ticket: UInt64, _ before: Focus, warningDecision: Bool) {
        guard policy.pending == ticket else { return }
        defer { policy.cancel() }
        report("Paste cancelled")
        guard choice != .cancel, let current = focus(app),
              policy.valid(ticket, sameProcess: !app.isTerminated && NSWorkspace.shared.frontmostApplication == app,
                           sameWindow: CFEqual(current.window, before.window), sameFocus: CFEqual(current.field, before.field),
                           sameClipboard: NSPasteboard.general.changeCount == version, trusted: authorized, tapEnabled: live)
        else { return }
        if choice == .redact {
            guard NSPasteboard.general.changeCount == version else { return }
            NSPasteboard.general.clearContents()
            if NSPasteboard.general.setString("[REDACTED]", forType: .string) { report("Redacted copy ready") }
            return
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false),
              NSWorkspace.shared.frontmostApplication == app, NSPasteboard.general.changeCount == version else { return }
        for event in [down, up] {
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: tag)
            event.postToPid(app.processIdentifier)
        }
        if warningDecision { blocked = max(0, blocked - 1) }
        report("Paste requested")
    }
}
