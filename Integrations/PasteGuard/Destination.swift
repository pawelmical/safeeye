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
    private var sampling: Task<Void,Never>?
    private var requestedAccessibility = false
    private var requestedEnhancedUI = false
    private(set) var app: NSRunningApplication?
    private(set) var snapshot: DestinationSnapshot?
    private(set) var epoch: UInt64 = 0
    var sampled: (Bool) -> Void = { _ in }
    var invalidate: () -> Void = {}

    func reset() {
        sampling?.cancel()
        sampling = nil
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

    private func requestEnhancedUI(_ app: NSRunningApplication, generation: UInt64) {
        requestedEnhancedUI = true
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.08)
        let key = "AXEnhancedUserInterface" as CFString
        var value: CFTypeRef?
        var writable: DarwinBoolean = false
        guard AXUIElementCopyAttributeValue(root,key,&value) == .success,
              value as? Bool == false,
              AXUIElementIsAttributeSettable(root,key,&writable) == .success, writable.boolValue,
              epoch == generation, app.isActive, !app.isTerminated,
              NSWorkspace.shared.frontmostApplication == app else { return }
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
                self.requestEnhancedUI(app,generation:generation)
                return nil
            }
            // Electron can defer its web accessibility tree until an assistive
            // client requests it. No focus, selection or value is set here.
            if !self.requestedAccessibility, self.epoch == generation,
               NSWorkspace.shared.frontmostApplication == app {
                self.requestedAccessibility = true
                let root = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(root,0.08)
                let key = "AXManualAccessibility" as CFString
                var value: CFTypeRef?
                if AXUIElementCopyAttributeValue(root,key,&value) == .success,
                   value as? Bool == false, self.epoch == generation, app.isActive,
                   !app.isTerminated {
                    _ = AXUIElementSetAttributeValue(root,key,kCFBooleanTrue)
                }
            }
            return nil
        }
    }

    func refresh(afterClick: Bool = false, _ sample: @escaping @MainActor (UInt64) -> DestinationSnapshot?) {
        sampling?.cancel()
        epoch &+= 1
        snapshot = nil
        sampled(false)
        invalidate()
        let generation = epoch
        // AX notifications can arrive before the new editor becomes queryable.
        // Recovery only prepares a future shortcut. Never resume a cancelled paste.
        sampling = Task { @MainActor [weak self] in
            for delay in [afterClick ? 35 : 0, 60, 180, 400, 900, 2000] {
                if delay > 0 {
                    do { try await Task.sleep(for:.milliseconds(delay)) } catch { return }
                }
                guard let self, !Task.isCancelled, generation == self.epoch else { return }
                guard let fresh = sample(generation) else { continue }
                guard !Task.isCancelled, generation == self.epoch, fresh.epoch == generation else { return }
                self.snapshot = fresh
                self.sampled(true)
                return
            }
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
