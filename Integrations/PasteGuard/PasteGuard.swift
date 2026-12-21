import AppKit
import ApplicationServices
import Carbon.HIToolbox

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
    @Published var stripFormatting = UserDefaults.standard.bool(forKey:"stripFormatting") {
        didSet {
            abort("Paste cancelled · settings changed")
            UserDefaults.standard.set(stripFormatting,forKey:"stripFormatting")
        }
    }
    @Published var ai = UserDefaults.standard.bool(forKey: "ai") {
        didSet { abort("Paste cancelled · settings changed"); UserDefaults.standard.set(ai, forKey: "ai") }
    }
    private var day = Calendar.current.startOfDay(for: Date())
    private var port: CFMachPort?
    private var policy = PastePolicy()
    private let warning = Warning()
    private let notice = PasteNotice()
    @Published private(set) var selectedApp: String?
    @Published private(set) var verified = false
    @Published private(set) var lastAction = "No paste checked yet"
    @Published private(set) var lastReason: String?
    /// While any app holds secure input, macOS withholds keystrokes from event taps.
    @Published private(set) var secureInput = false
    /// Taps macOS disabled and SafeEye re-enabled today.
    @Published private(set) var restarts = 0
    // The last stop was a tap or access failure that can heal without user action.
    @Published private(set) var retry = false
    // A notice about unchecked pastes was shown for the current outage.
    private var announced = false

    // Display state only. The guard checks the actual target again before delivery.
    @Published private(set) var permissionMissing = false

    private func checkSystemVersion() {
        #if DEBUG
        // Isolated receiver tests must not mark the user's system as checked.
        guard !metrics else { return }
        #endif
        let defaults = UserDefaults.standard
        let key = "lastLaunchSystemVersion"
        let check = SystemCheck(previous:defaults.string(forKey:key),
                                current:ProcessInfo.processInfo.operatingSystemVersionString)
        guard enabled, check.changed else { return }
        var startupIssue: String?
        let missing = AppCatalog.entries(Set(apps)).filter {
            !$0.urls.isEmpty && !AppAccess.system.allows($0.id)
        }
        if !active { startupIssue = message }
        else if !missing.isEmpty { startupIssue = "Review app permissions in Settings." }
        else if ai && !Intelligence.available { startupIssue = "On-device AI unavailable. Local rules remain active." }
        if let startupIssue {
            notice.show(startupIssue,title:"SafeEye · System check")
        }
        defaults.set(check.current,forKey:key)
    }

    var status: GuardStatus {
        .resolve(enabled:enabled,live:active,selected:selectedApp != nil,secureInput:secureInput,verified:verified,targetAllowed:!permissionMissing)
    }

    private func feedback(_ text: String) {
        lastAction = text
        report(text)
        let hint: String
        switch text {
        case "App permission required":
            hint = "Review SafeEye in Privacy & Security → " + AppAccess.pane + "."
        case "Unable to verify destination":
            hint = "SafeEye couldn’t confirm the text field. Click it and press ⌘V again."
        case "Paste cancelled · focus changed", "Paste cancelled · application changed":
            hint = "The destination changed. Check the text field and press ⌘V again."
        case "Paste cancelled · other input":
            hint = "Another click or keystroke interrupted the paste. Press ⌘V to try again."
        case "Incomplete scan · paste cancelled":
            hint = "Copy a smaller selection as plain text and try again."
        case "Plain text copied":
            hint = "Formatting removed. Press ⌘V again to check and paste the text."
        case "Plain text replacement failed", "Paste cancelled · plain text or destination changed":
            hint = "Check your clipboard and the destination before trying again."
        case "Clipboard changed · paste cancelled":
            hint = "The clipboard changed. Check what you copied before retrying."
        case "Paste cancelled · timeout":
            hint = "The check or decision expired. Press ⌘V to start a new check."
        default: return
        }
        let generation = watch.epoch
        Task { [weak self] in
            guard let self, self.active, self.policy.pending == nil,
                  self.watch.epoch == generation, self.lastAction == text else { return }
            self.notice.show(hint, title: text == "Plain text copied" ? "SafeEye · Plain text copied" : "SafeEye · Paste cancelled")
        }
    }
    private var monitor: Timer?
    private var activation: NSObjectProtocol?

    private var authorized: Bool { AXIsProcessTrusted() && CGPreflightPostEventAccess() }
    func requestAccess() {
        if AppAccess.system.scoped {
            // macOS 27.3 uses a user-selected app list. Never ask for all targets.
            if !AXIsProcessTrusted() || permissionMissing {
                openPrivacySettings()
            } else if !CGPreflightPostEventAccess() {
                _ = CGRequestPostEventAccess()
            }
        } else if !AXIsProcessTrusted() {
            // Verified SDK constant imported as mutable global under Swift 6.
            let key = "AXTrustedCheckOptionPrompt"
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        } else if !CGPreflightPostEventAccess() {
            _ = CGRequestPostEventAccess()
        }
    }
    func openPrivacySettings() {
        let pane = AppAccess.system.scoped ? "" : "?Privacy_Accessibility"
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security" + pane) {
            NSWorkspace.shared.open(url)
        }
    }

    private var live: Bool {
        guard let port else { return false }
        return CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port)
    }

    private func report(_ text: String) {
        message = text
        if metrics {
            let status = text.hasPrefix("Paste held") ? "Paste held" : text
            diagnostic(status)
        }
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

    private var outcome = PasteOutcome()
    private var lifecycle = [NSObjectProtocol]()
    private var suspended = Set<String>()

    private func observeLifecycle() {
        guard lifecycle.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        lifecycle.append(center.addObserver(forName:NSWorkspace.didLaunchApplicationNotification,
            object:nil,queue:.main) { [weak self] note in
            let launched = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let launched { self?.register(launched) }
            }
        })
        let events: [(Notification.Name,String,Bool)] = [
            (NSWorkspace.willSleepNotification,"sleep",true),
            (NSWorkspace.didWakeNotification,"sleep",false),
            (NSWorkspace.screensDidSleepNotification,"display",true),
            (NSWorkspace.screensDidWakeNotification,"display",false),
            (NSWorkspace.sessionDidResignActiveNotification,"session",true),
            (NSWorkspace.sessionDidBecomeActiveNotification,"session",false),
            (Notification.Name("com.apple.screenIsLocked"),"lock",true),
            (Notification.Name("com.apple.screenIsUnlocked"),"lock",false)
        ]
        for (name,key,down) in events {
            let source: NotificationCenter = key == "lock" ? DistributedNotificationCenter.default() : center
            lifecycle.append(source.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if down { self.suspended.insert(key) } else { self.suspended.remove(key) }
                    if self.enabled { self.install() }
                }
            })
        }
        lifecycle.append(center.addObserver(forName:NSWorkspace.didTerminateApplicationNotification,
            object:nil,queue:.main) { [weak self] note in
            let ended = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, let ended else { return }
                if let tap = self.ports.removeValue(forKey:ended) { CFMachPortInvalidate(tap) }
                guard self.watch.app == ended else { return }
                self.detach()
                self.report("Paste cancelled · destination closed")
            }
        })
    }

    private func account(released: Bool) {
        if let category = outcome.end(released:released) {
            refreshDay()
            blocked += 1
            last = category
        }
    }

    private func cancel() {
        account(released:false)

        policy.cancel()
        work?.cancel(); work = nil
        expiry?.cancel(); expiry = nil
        permit = nil
        warning.dismiss()
    }

    private func stop(_ reason: String) {
        cancel()
        active = false
        detach()
        for tap in ports.values { CFMachPortInvalidate(tap) }
        ports.removeAll()
        if let port { CFMachPortInvalidate(port) }
        port = nil
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        report(reason)
    }

    private func refreshDay() {
        if !Calendar.current.isDateInToday(day) {
            scanned = 0
            blocked = 0
            restarts = 0
            day = Date()
        }
    }

    @discardableResult
    func install() -> Bool {
        observeLifecycle()
        supervise()
        stop("Paused")
        retry = false
        guard suspended.isEmpty else { report("Session inactive"); return false }
        defer { checkSystemVersion() }
        do { vault = try Protected.load() }
        catch { vault = nil; report("Keychain unavailable"); return false }
        guard enabled else { return false }
        guard !apps.isEmpty else { report("No apps selected"); return false }
        retry = true
        guard AXIsProcessTrusted() else { report(AppAccess.pane + " permission required"); announce(); return false }
        guard CGPreflightPostEventAccess() else { report("Event posting denied"); announce(); return false }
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
            announce()
            return false
        }
        port = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        guard live else { stop("Tap disabled"); announce(); return false }
        active = true
        retry = false
        announced = false
        for app in NSWorkspace.shared.runningApplications { register(app) }
        report("Tap enabled")
        attach()
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.attach() }
        }
        refreshSecureInput()
        return true
    }

    /// One health check every 5 seconds for the life of the app. No pasteboard
    /// access. macOS can revoke trust or disable a tap without a callback.
    private func supervise() {
        guard monitor == nil else { return }
        monitor = Timer.scheduledTimer(withTimeInterval:5,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHealth() }
        }
        monitor?.tolerance = 1
        #if DEBUG
        // Test only: disable every tap once, as macOS does after a slow callback.
        if let index = CommandLine.arguments.firstIndex(of:"--debug-disable-taps-after"),
           let delay = Double(CommandLine.arguments.dropFirst(index+1).first ?? "") {
            Task { [weak self] in
                try? await Task.sleep(for:.seconds(delay))
                guard let self else { return }
                for tap in [self.port].compactMap({ $0 }) + Array(self.ports.values) {
                    CGEvent.tapEnable(tap:tap,enable:false)
                }
                self.report("Debug · taps disabled")
            }
        }
        #endif
    }

    private func checkHealth() {
        refreshDay()
        refreshSecureInput()
        if active, selectedApp != nil, let front = NSWorkspace.shared.frontmostApplication,
           apps.contains(front.bundleIdentifier ?? "") {
            let denied = !AppAccess.system.allows(front.bundleIdentifier)
            if denied != permissionMissing { attach() }
        }
        let endpointLive = endpoint.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap:$0) }
        switch TapRecovery.check(enabled:enabled,suspended:!suspended.isEmpty,authorized:authorized,active:active,
                                 live:live,endpointLive:endpointLive,retry:retry) {
        case .none: break
        case .reenable: restart("Tap disabled")
        case .reinstall: install()
        case .stop:
            stop("Access lost · waiting for permission")
            retry = true
            announce()
        }
    }

    /// Re-enables every disabled tap at once. Anything pending is cancelled, since
    /// input may have passed unchecked while a tap was off.
    private func restart(_ reason: String) {
        abort("Paste cancelled · protection restarted")
        for tap in [port].compactMap({ $0 }) + Array(ports.values)
            where CFMachPortIsValid(tap) && !CGEvent.tapIsEnabled(tap:tap) {
            CGEvent.tapEnable(tap:tap,enable:true)
        }
        refreshDay()
        restarts += 1
        lastAction = reason + " · protection restarted"
        report(lastAction)
        let endpointLive = endpoint.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap:$0) } ?? true
        if !live || !endpointLive {
            // Never invalidate a tap from inside its own callback.
            Task { [weak self] in self?.install() }
        } else if watch.app != nil {
            // Recheck the destination outside the callback.
            Task { [weak self] in
                guard let self, let app = self.watch.app, app == NSWorkspace.shared.frontmostApplication else { return }
                self.attach()
            }
        }
    }

    private func refreshSecureInput() {
        let on = IsSecureEventInputEnabled()
        guard on != secureInput else { return }
        secureInput = on
        report(on ? "Secure input on · ⌘V hidden" : "Secure input off")
        if on { announce() } else if active { announced = false }
    }

    /// Tells the user once per outage that ⌘V in the frontmost selected app is not
    /// being checked. Only a fixed text is shown.
    private func announce() {
        guard enabled, !announced, let app = NSWorkspace.shared.frontmostApplication,
              apps.contains(app.bundleIdentifier ?? "") else { return }
        announced = true
        notice.show(secureInput && active
                    ? "Another app turned on secure input, such as a password field or Secure Keyboard Entry. SafeEye can’t see ⌘V until it ends."
                    : "macOS stopped SafeEye from seeing ⌘V. It will retry every 5 seconds. Check the menu.",
                    title:"SafeEye · ⌘V is not checked")
    }


    private let watch = DestinationWatch()
    private var recovery: Task<Void,Never>?
    private var ports = [NSRunningApplication:CFMachPort]()
    private var endpoint: CFMachPort?
    private var work: Task<Void,Never>?
    private var expiry: Task<Void,Never>?
    private var permit: (ticket:UInt64, tag:Int64, target:DestinationSnapshot, version:Int)?

    private var ready: Bool {
        guard active, enabled, live, let endpoint else { return false }
        return CFMachPortIsValid(endpoint) && CGEvent.tapIsEnabled(tap:endpoint)
    }

    private func detach() {
        recovery?.cancel()
        recovery = nil
        notice.hide()
        permissionMissing = false
        selectedApp = nil
        verified = false
        cancel()
        watch.reset()
        endpoint = nil
    }

    private func attach(attempt: Int = 0) {
        let interrupted = policy.pending != nil
        detach()
        if interrupted { feedback("Paste cancelled · application changed") }
        report("Tap ready · destination checked per paste")
        guard active, let app = NSWorkspace.shared.frontmostApplication,
              apps.contains(app.bundleIdentifier ?? "") else { return }
        selectedApp = app.localizedName ?? app.bundleIdentifier
        guard AppAccess.system.allows(app.bundleIdentifier) else {
            permissionMissing = true
            if let tap = ports.removeValue(forKey:app) { CFMachPortInvalidate(tap) }
            report("App permission required")
            return
        }
        watch.sampled = { [weak self] valid in
            guard let self else { return }
            self.verified = valid && self.ready
            if self.metrics { self.diagnostic(self.verified ? "Field ready" : "Field unverified") }
        }
        if metrics { report("Selected application active") }
        if secureInput { announce() }
        watch.invalidate = { [weak self] in self?.abort("Paste cancelled · focus changed") }
        register(app)
        endpoint = ports[app]
        guard ready, watch.attach(app) else {
            let epoch = watch.epoch
            if let delay = FocusRecovery.delay(at:attempt, sameProcess:app == NSWorkspace.shared.frontmostApplication,
                                                pending:policy.pending != nil) {
                recovery = Task { [weak self] in
                    do { try await Task.sleep(for:delay) } catch { return }
                    guard let self, self.active, self.watch.epoch == epoch, self.policy.pending == nil,
                          !app.isTerminated, NSWorkspace.shared.frontmostApplication == app else { return }
                    self.attach(attempt:attempt+1)
                }
            }
            report("Unable to verify destination")
            return
        }
    }

    private func register(_ app: NSRunningApplication) {
        guard active, !app.isTerminated, app.processIdentifier > 0, apps.contains(app.bundleIdentifier ?? ""),
              ports[app] == nil, AppAccess.system.allows(app.bundleIdentifier) else { return }
        let callback: CGEventTapCallBack = { _,type,event,context in
            nonisolated(unsafe) let borrowed = event
            let pid = pid_t(Int(bitPattern:context))
            let drop = MainActor.assumeIsolated {
                PasteGuard.shared.suppress(type,borrowed,destination:pid)
            }
            return drop ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreateForPid(pid:app.processIdentifier,place:.headInsertEventTap,
                options:.defaultTap,eventsOfInterest:1 << CGEventType.keyDown.rawValue,callback:callback,
                userInfo:UnsafeMutableRawPointer(bitPattern:Int(app.processIdentifier))),
              let source = CFMachPortCreateRunLoopSource(nil,tap,0) else {
            report("Unable to verify destination · process tap unavailable")
            return
        }
        ports[app] = tap
        CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)
        CGEvent.tapEnable(tap:tap,enable:true)

    }

    private func abort(_ reason: String) {
        guard policy.pending != nil else { return }
        cancel()
        feedback(reason)
    }

    private func expire(_ id: UInt64) {
        expiry?.cancel()
        let deadline = policy.deadline
        expiry = Task {
            try? await Task.sleep(until:deadline,clock:.continuous)
            if !Task.isCancelled && policy.pending == id { abort("Paste cancelled · timeout") }
        }
    }

    private func suppress(_ type: CGEventType, _ event: CGEvent, destination: pid_t? = nil) -> Bool {
        let direct = destination != nil
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // The tap is already off. Turn it back on before doing anything else.
            restart(type == .tapDisabledByTimeout ? "Tap timed out" : "Tap disabled by input")
            return false
        }
        guard type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == 9,
              event.flags.intersection([.maskCommand,.maskAlternate,.maskControl,.maskShift]) == .maskCommand
        else {
            let panelClick = type == .leftMouseDown && policy.phase == .awaitingDecision
                && warning.contains(event.unflippedLocation)
            if policy.pending != nil && !panelClick {
                abort("Paste cancelled · other input")
            }
            // Some editors never send a focus notification after a click.
            // Defer all AX work until the mouse event reaches the app.
            if type == .leftMouseDown, policy.pending == nil, let app = watch.app,
               app.isActive, !panelClick {
                watch.changed(afterClick:true)
                // Mouse clicks still arrive under secure input. Keystrokes do not.
                Task { [weak self] in self?.refreshSecureInput() }
            }
            return false
        }
        let start = DispatchTime.now().uptimeNanoseconds
        #if DEBUG
        // Test only: block the first ⌘V long enough for macOS to disable the tap.
        if Self.stallOnce {
            Self.stallOnce = false
            Thread.sleep(forTimeInterval:3)
        }
        #endif
        defer { measure("callback",start) }
        let pid = event.getIntegerValueField(.eventTargetUnixProcessID)
        guard let app = NSWorkspace.shared.frontmostApplication else {
            abort("Paste cancelled"); feedback("Unable to verify destination"); return true
        }
        let matches = (pid <= 0 || pid == Int64(app.processIdentifier)) && (!direct || (destination == app.processIdentifier && app == watch.app))
        if metrics { diagnostic(direct ? "Process shortcut" : "Session shortcut") }
        switch PastePolicy.route(id:app.bundleIdentifier,selected:apps,matches:matches) {
        case .pass: return false
        case .drop:
            abort("Paste cancelled"); feedback("Unable to verify destination")
            if destination == app.processIdentifier && watch.app != app { Task { attach() } }
            return true
        case .inspect: break
        }
        if event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) {
            guard direct, let permit, ready, permit.target.current,
                  policy.consume(permit.ticket,epoch:watch.epoch,expected:permit.tag,
                                 tag:event.getIntegerValueField(.eventSourceUserData),
                                 sameVersion:NSPasteboard.general.changeCount == permit.version) else { return true }
            account(released:true)
            self.permit = nil
            expiry?.cancel()
            return false
        }
        let click = watch.clickCheck
        guard ready, let before = watch.snapshot ?? click?.previous, before.app == app, before.current else {
            let generation = watch.epoch
            Task {
                guard active, enabled, watch.epoch == generation, policy.pending == nil,
                      NSWorkspace.shared.frontmostApplication == app else { return }
                if watch.app != app || !ready { attach() }
                else if watch.snapshot == nil && !watch.recovering { watch.changed() }
                feedback(permissionMissing ? "App permission required" : "Unable to verify destination")
            }
            return true
        }
        guard let id = policy.begin(repeated:event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                                    epoch:click?.epoch ?? before.epoch) else { return true }
        let version = NSPasteboard.general.changeCount
        expire(id)
        work = Task {
            if let click {
                let fresh = await click.first.value
                guard !Task.isCancelled, policy.pending == id else { return }
                guard let fresh, click.matches(fresh), watch.epoch == click.epoch else {
                    abort("Unable to verify destination"); return
                }
                await inspect(fresh,version,id,start)
            } else {
                await inspect(before,version,id,start)
            }
        }
        return true
    }

    private func verify(_ target: DestinationSnapshot) -> Bool {
        let start = DispatchTime.now().uptimeNanoseconds
        defer { measure("destination",start) }
        return ready && authorized && AppAccess.system.allows(target.bundle) && watch.confirm(target)
    }

    private func inspect(_ target: DestinationSnapshot, _ version: Int, _ id: UInt64, _ start: UInt64) async {
        guard policy.pending == id else { return }
        notice.hide()
        guard policy.advance(id,.inspecting,epoch:watch.epoch), verify(target), let vault else {
            abort("Unable to verify destination"); return
        }
        let snapshot: ClipboardSnapshot
        let tick = DispatchTime.now().uptimeNanoseconds
        do { snapshot = try ClipboardSnapshot.capture(.general,version:version) }
        catch ClipboardSnapshot.Failure.changed { abort("Clipboard changed · paste cancelled"); return }
        catch { abort("Incomplete scan · paste cancelled"); return }
        measure("clipboard",tick)
        let useAI = ai
        guard !Task.isCancelled, policy.pending == id, ContinuousClock.now < policy.deadline else { return }
        let analysis = Task.detached { await snapshot.inspect(vault:vault,ai:useAI) }
        let result = await withTaskCancellationHandler { await analysis.value } onCancel: { analysis.cancel() }
        guard policy.pending == id, !Task.isCancelled, let assessment = result else { return }
        let finding = assessment.finding
        refreshDay()
        scanned += 1
        let stamp = snapshot.stamp
        let finish: (Warning.Choice) -> Void = { [weak self] choice in
            self?.finish(choice,target,stamp,id,start,assessment:assessment)
        }
        guard NSPasteboard.general.changeCount == version else { abort("Clipboard changed · paste cancelled"); return }
        switch assessment.automaticDelivery(stripFormatting:stripFormatting) {
        case .original: finish(.allow); return
        case .plain(let approved):
            guard approved == stamp else { abort("Clipboard changed · paste cancelled"); return }
            finish(.pastePlain)
            return
        case .ask: break
        }
        guard verify(target), policy.advance(id,.awaitingDecision,epoch:watch.epoch) else {
            abort("Paste cancelled · destination or timeout"); return
        }
        outcome.hold(finding)
        lastReason = finding.category + " · " + assessment.source.rawValue
        lastAction = "Paste held"
        report("Paste held · " + finding.category)
        expire(id)
        warning.show(assessment,app:target.app.localizedName ?? target.bundle,completion:finish)
    }

    private func finish(_ choice: Warning.Choice, _ target: DestinationSnapshot, _ stamp: ClipboardSnapshot.Stamp,
                        _ id: UInt64, _ start: UInt64, assessment: ClipboardSnapshot.Assessment) {
        guard policy.pending == id else { return }
        let permitted = switch choice {
        case .cancel: false
        case .plain, .pastePlain: assessment.plainCopy == stamp && assessment.finding.verdict == .review
        case .pasteSensitive: assessment.sensitivePaste == stamp && !assessment.original && assessment.finding.verdict != .allow
        case .discardAlternate: assessment.textOnlyPaste == stamp && !assessment.original && assessment.finding.verdict != .allow
        case .allow, .redact: assessment.original && stamp.canReplay
        }
        if metrics && policy.phase == .awaitingDecision { diagnostic(choice == .cancel ? "Cancel selected" : "Decision selected") }
        let automatic = choice == .pastePlain && policy.phase == .inspecting
        guard choice != .cancel, permitted else { abort("Paste cancelled"); return }
        let validated = automatic
            ? assessment.automaticDelivery(stripFormatting:stripFormatting) == .plain(stamp)
                && policy.validatePlainFallback(id,epoch:watch.epoch)
            : policy.advance(id,.validating,epoch:watch.epoch)
        guard validated else {
            abort("Paste cancelled"); return
        }
        let board = NSPasteboard.general
        guard let current = try? ClipboardSnapshot.capture(board,version:stamp.version), current.stamp == stamp else {
            abort("Clipboard changed · paste cancelled"); return
        }
        let checking = DispatchTime.now().uptimeNanoseconds
        let fresh = DestinationSnapshot.sample(target.app,epoch:watch.epoch)
        guard policy.pending == id, target.epoch == watch.epoch else { return }
        guard let fresh, policy.valid(id,sameProcess:target.current && fresh.pid == target.pid,
                           sameWindow:CFEqual(target.window,fresh.window),
                           sameFocus:CFEqual(target.field,fresh.field) && target.epoch == watch.epoch,
                           sameClipboard:board.changeCount == stamp.version,trusted:authorized && AppAccess.system.allows(target.bundle),tapEnabled:ready)
        else {
            if board.changeCount != stamp.version { abort("Clipboard changed · paste cancelled"); return }
            watch.changed()
            return
        }
        measure("validation",checking)
        guard board.changeCount == stamp.version else { abort("Clipboard changed · paste cancelled"); return }
        var delivery = stamp
        if choice == .pastePlain || choice == .pasteSensitive || choice == .discardAlternate {
            let authorization = switch choice {
            case .pasteSensitive: assessment.sensitivePaste
            case .discardAlternate: assessment.textOnlyPaste
            default: assessment.plainCopy
            }
            guard policy.advance(id,.replacingPlain,epoch:watch.epoch),
                  let replacement = current.replaceWithPlain(on:board,authorized:authorization) else {
                abort("Plain text replacement failed"); return
            }
            // Check the exact approved bytes in the new generation, then
            // recheck the original destination. Never retry with rich data.
            guard policy.advance(id,.validating,epoch:watch.epoch),
                  verify(target), policy.pending == id,
                  let latest = try? ClipboardSnapshot.capture(board,version:replacement.version),
                  latest.stamp == replacement else {
                abort("Paste cancelled · plain text or destination changed"); return
            }
            delivery = replacement
        }
        if choice == .plain || choice == .redact {
            guard policy.advance(id,.finished,epoch:watch.epoch) else { abort("Paste cancelled"); return }
            expiry?.cancel()
            account(released:false)
            if choice == .plain {
                feedback(current.copyPlain(to:board,authorized:assessment.plainCopy) ? "Plain text copied" : "Copy failed")
                return
            }
            let generation = board.clearContents()
            feedback(board.changeCount == generation && board.setString("[REDACTED]",forType:.string)
                   ? "Redacted copy ready" : "Copy failed")
            return
        }
        guard let down = CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:false) else {
            abort("Paste cancelled"); return
        }
        let tag = Int64.random(in:1...Int64.max)
        for event in [down,up] {
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData,value:tag)
        }
        guard ready, authorized, AppAccess.system.allows(target.bundle), target.current, board.changeCount == delivery.version,
              policy.advance(id,.replaying,epoch:watch.epoch)
        else { abort("Paste cancelled"); return }
        permit = (id,tag,target,delivery.version)
        expire(id)
        down.postToPid(target.pid)
        up.postToPid(target.pid)
        measure("request",start)
        feedback(automatic ? "Plain text paste requested" : "Paste requested")
    }

    private func diagnostic(_ status: String) {
        Task { FileHandle.standardOutput.write(Data((status + "\n").utf8)) }
    }

    private var samples = [String:[Double]]()
    private func measure(_ key: String, _ start: UInt64) {
        guard metrics else { return }
        samples[key,default:[]].append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
        if samples[key]!.count == 100 {
            let sorted = samples.removeValue(forKey:key)!.sorted()
            let line = String(format:"%@ n=100 median=%.4f p95=%.4f ms\n",key,(sorted[49]+sorted[50])/2,sorted[94])
            Task { FileHandle.standardOutput.write(Data(line.utf8)) }
        }
    }
    #if DEBUG
    private static var stallOnce = CommandLine.arguments.contains("--debug-stall-once")
    private let metrics = CommandLine.arguments.contains("--metrics")
    #else
    private var metrics: Bool { false }
    #endif
}
