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

    static func sample(_ app: NSRunningApplication, epoch: UInt64) -> Self? {
        guard !app.isTerminated, let bundle = app.bundleIdentifier, let url = app.bundleURL else { return nil }
        let pid = app.processIdentifier
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.08)
        func read(_ key: String) -> AXUIElement? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success,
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
    private(set) var app: NSRunningApplication?
    private(set) var snapshot: DestinationSnapshot?
    private(set) var epoch: UInt64 = 0
    var sampled: (Bool) -> Void = { _ in }
    var invalidate: () -> Void = {}

    func reset() {
        epoch &+= 1
        snapshot = nil
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        }
        observer = nil
        app = nil
    }

    func changed() {
        refresh { [weak self] generation in
            guard let self, let app = self.app, self.observer != nil else { return nil }
            return DestinationSnapshot.sample(app,epoch:generation)
        }
    }

    func refresh(_ sample: @escaping @MainActor (UInt64) -> DestinationSnapshot?) {
        epoch &+= 1
        snapshot = nil
        sampled(false)
        invalidate()
        let generation = epoch
        Task { @MainActor in
            guard generation == epoch else { return }
            let fresh = sample(generation)
            if generation == epoch {
                snapshot = fresh
                sampled(fresh != nil)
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
