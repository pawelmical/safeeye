import AppKit
import ApplicationServices

@MainActor
struct DestinationSnapshot {
    let app: NSRunningApplication
    let pid: pid_t
    let bundle: String
    let url: URL
    let window: AXUIElement
    let field: AXUIElement
    let epoch: UInt64

    var current: Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        return !app.isTerminated && front == app && front.processIdentifier == pid &&
            front.bundleIdentifier == bundle && front.bundleURL == url
    }

    static func accepts(role: String, sameWindow: Bool) -> Bool {
        sameWindow && [kAXTextAreaRole,kAXTextFieldRole].contains(role)
    }

    static func sample(_ app: NSRunningApplication, epoch: UInt64,
                       focusFailure: (AXError) -> Void = { _ in }) -> Self? {
        guard !app.isTerminated, let bundle = app.bundleIdentifier, let url = app.bundleURL else { return nil }
        let pid = app.processIdentifier
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.08)
        func read(_ key: String) -> AXUIElement? {
            var value: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(element,key as CFString,&value)
            if result != .success && key == kAXFocusedUIElementAttribute { focusFailure(result) }
            guard result == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            let child = value as! AXUIElement
            var owner: pid_t = 0
            guard AXUIElementGetPid(child,&owner) == .success, owner == pid else { return nil }
            return child
        }
        guard let window = read(kAXFocusedWindowAttribute), let field = read(kAXFocusedUIElementAttribute),
              !CFEqual(window,field), !CFEqual(field,element) else { return nil }
        AXUIElementSetMessagingTimeout(field,0.08)
        var role: CFTypeRef?
        var owner: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field,kAXRoleAttribute as CFString,&role) == .success,
              AXUIElementCopyAttributeValue(field,kAXWindowAttribute as CFString,&owner) == .success,
              let owner, let role = role as? String, accepts(role:role,sameWindow:CFEqual(window,owner))
        else { return nil }
        let result = Self(app:app,pid:pid,bundle:bundle,url:url,window:window,field:field,epoch:epoch)
        return result.current ? result : nil
    }

    func matches(_ generation: UInt64) -> Bool {
        guard epoch == generation, current, let fresh = Self.sample(app,epoch:generation) else { return false }
        return CFEqual(window,fresh.window) && CFEqual(field,fresh.field)
    }
}

@MainActor
final class DestinationWatch {
    private var observer: AXObserver?
    // A pre-click identity can only constrain a shortcut, never authorize one.
    struct ClickCheck {
        let previous: DestinationSnapshot
        let epoch: UInt64
        let first: Task<DestinationSnapshot?,Never>

        @MainActor func matches(_ fresh: DestinationSnapshot?) -> Bool {
            guard let fresh, fresh.epoch == epoch else { return false }
            return previous.app == fresh.app && previous.pid == fresh.pid &&
                previous.bundle == fresh.bundle && previous.url == fresh.url &&
                CFEqual(previous.window,fresh.window) && CFEqual(previous.field,fresh.field)
        }
    }
    private(set) var clickCheck: ClickCheck?
    private(set) var firstSample: Task<DestinationSnapshot?,Never>?
    private var sampling: Task<Void,Never>?
    var recovering: Bool { firstSample != nil || sampling != nil }

    private func stopSampling() {
        clickCheck = nil
        firstSample?.cancel()
        firstSample = nil
        sampling?.cancel()
        sampling = nil
    }
    private var requestedAccessibility = false
    private var requestedEnhancedUI = false
    private(set) var app: NSRunningApplication?
    private(set) var snapshot: DestinationSnapshot?
    private(set) var epoch: UInt64 = 0
    var sampled: (Bool) -> Void = { _ in }
    var invalidate: () -> Void = {}

    func reset() {
        stopSampling()
        requestedAccessibility = false
        requestedEnhancedUI = false
        epoch &+= 1
        snapshot = nil
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        }
        observer = nil
        app = nil
    }

    // A missed AX notification must not leave a stale editor cached forever.
    // Never let an old transaction invalidate a newer observation.
    func confirm(_ target: DestinationSnapshot) -> Bool {
        guard target.epoch == epoch else { return false }
        let matches = target.matches(epoch)
        guard target.epoch == epoch else { return false }
        if !matches { changed() }
        return matches
    }

    // ChatGPT can report no focused element until its web accessibility tree
    // is enabled. Never use the request result as evidence of a focused field.
    static func needsEnhancedUI(bundle: String?, focusError: AXError?, attempted: Bool) -> Bool {
        bundle == "com.openai.codex" && focusError == .noValue && !attempted
    }

    static func retryAccessibilityRead(_ error: AXError) -> Bool {
        error == .cannotComplete || error == .noValue
    }

    private func requestAccessibility(_ app: NSRunningApplication, generation: UInt64, enhanced: Bool) {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.08)
        let key = (enhanced ? "AXEnhancedUserInterface" : "AXManualAccessibility") as CFString
        var value: CFTypeRef?
        var status = AXUIElementCopyAttributeValue(root,key,&value)
        var writable: DarwinBoolean = true
        if status == .success, value as? Bool == false, enhanced {
            status = AXUIElementIsAttributeSettable(root,key,&writable)
        }
        // A transient read must not consume the one request for this attachment.
        guard epoch == generation, app.isActive, !app.isTerminated,
              NSWorkspace.shared.frontmostApplication == app,
              !Self.retryAccessibilityRead(status) else { return }
        if enhanced { requestedEnhancedUI = true } else { requestedAccessibility = true }
        guard status == .success, value as? Bool == false, writable.boolValue else { return }
        // Some builds return notImplemented even when the tree becomes available.
        // Only a subsequent normal sample can establish the destination.
        _ = AXUIElementSetAttributeValue(root,key,kCFBooleanTrue)
    }

    func changed(afterClick: Bool = false) {
        refresh(afterClick:afterClick) { [weak self] generation in
            guard let self, let app = self.app, self.observer != nil else { return nil }
            guard app.isActive, !app.isTerminated else { return nil }
            var focusError: AXError?
            if let fresh = DestinationSnapshot.sample(app,epoch:generation,focusFailure:{ focusError = $0 }) {
                return fresh
            }
            guard self.epoch == generation else { return nil }
            if Self.needsEnhancedUI(bundle:app.bundleIdentifier,focusError:focusError,
                                    attempted:self.requestedEnhancedUI) {
                self.requestAccessibility(app,generation:generation,enhanced:true)
            } else if !self.requestedAccessibility, NSWorkspace.shared.frontmostApplication == app {
                self.requestAccessibility(app,generation:generation,enhanced:false)
            }
            return nil
        }
    }

    func refresh(afterClick: Bool = false, _ sample: @escaping @MainActor (UInt64) -> DestinationSnapshot?) {
        let previous = snapshot
        stopSampling()
        epoch &+= 1
        let generation = epoch
        snapshot = nil
        sampled(false)
        invalidate()
        guard generation == epoch else { return }
        // Only this first post-click sample may serve a shortcut already in flight.
        // Subsequent recovery prepares future shortcuts only.
        let first = Task { @MainActor [weak self] () -> DestinationSnapshot? in
            if afterClick {
                do { try await Task.sleep(for:.milliseconds(35)) } catch { return nil }
            }
            guard let self, !Task.isCancelled, generation == self.epoch else { return nil }
            let fresh = sample(generation)
            guard !Task.isCancelled, generation == self.epoch else { return nil }
            self.clickCheck = nil
            self.firstSample = nil
            if let fresh, fresh.epoch == generation {
                self.snapshot = fresh
                self.sampled(true)
                return fresh
            }
            self.sampling = Task { @MainActor [weak self] in
                defer { if self?.epoch == generation { self?.sampling = nil } }
                for delay in [60,180,400,900,2000] {
                    do { try await Task.sleep(for:.milliseconds(delay)) } catch { return }
                    guard let self, !Task.isCancelled, generation == self.epoch else { return }
                    guard let fresh = sample(generation) else { continue }
                    guard !Task.isCancelled, generation == self.epoch, fresh.epoch == generation else { return }
                    self.snapshot = fresh
                    self.sampled(true)
                    return
                }
            }
            return nil
        }
        firstSample = first
        if afterClick, let previous {
            clickCheck = ClickCheck(previous:previous,epoch:generation,first:first)
        }
    }

    func attach(_ target: NSRunningApplication) -> Bool {
        let pid = target.processIdentifier
        var token: AXObserver?
        guard AXObserverCreate(pid, { _,_,_,context in
            nonisolated(unsafe) let ref = context
            MainActor.assumeIsolated {
                Unmanaged<DestinationWatch>.fromOpaque(ref!).takeUnretainedValue().changed()
            }
        },&token) == .success, let token else { return false }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element,0.08)
        for key in [kAXFocusedWindowChangedNotification,kAXFocusedUIElementChangedNotification] {
            guard AXObserverAddNotification(token,element,key as CFString,
                Unmanaged.passUnretained(self).toOpaque()) == .success else { return false }
        }
        app = target
        observer = token
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(token),.commonModes)
        changed()
        return true
    }
}
