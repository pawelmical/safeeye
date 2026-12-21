import ApplicationServices
import Foundation

/// A trust check is advisory. Never reuse a previous result to authorize a paste.
struct AppAccess {
    let scoped: Bool
    let global: () -> Bool
    let target: (String) -> Bool

    static var system: Self {
        let scoped: Bool
        if #available(macOS 27.3, *) { scoped = true } else { scoped = false }
        return Self(scoped:scoped, global:{ AXIsProcessTrusted() }, target:{ id in
            // SDK 27.3 kAXTrustedCheckOptionTargetBundleIdentifier. Keep building with SDK 26.
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionTargetBundleIdentifier":id] as CFDictionary)
        })
    }

    func allows(_ id: String?) -> Bool {
        guard let id, !id.isEmpty else { return false }
        return scoped ? target(id) : global()
    }

    static var pane: String { system.scoped ? "System & App Protection Override" : "Accessibility" }
}

struct SystemCheck {
    let previous: String?
    let current: String
    var changed: Bool { previous != current }
}
