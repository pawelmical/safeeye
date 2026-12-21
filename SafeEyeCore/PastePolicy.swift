struct PastePolicy {
    enum Phase { case idle, captured, inspecting, awaitingDecision, validating, replacingPlain, replaying, finished, cancelled }
    enum Route { case pass, inspect, drop }
    static func route(id: String?, selected: [String], matches: Bool) -> Route {
        guard matches, let id, !id.isEmpty else { return .drop }
        return selected.contains(id) ? .inspect : .pass
    }
    private(set) var phase = Phase.idle
    private(set) var pending: UInt64?
    private(set) var deadline = ContinuousClock.now
    private var epoch: UInt64 = 0
    private var generation: UInt64 = 0
    private var mayReplace = false

    mutating func begin(repeated: Bool, epoch: UInt64 = 0, now: ContinuousClock.Instant = .now) -> UInt64? {
        guard pending == nil, !repeated else { return nil }
        generation &+= 1
        pending = generation
        self.epoch = epoch
        mayReplace = false
        deadline = now + .seconds(4)
        phase = .captured
        return generation
    }

    mutating func advance(_ id: UInt64, _ next: Phase, epoch: UInt64, now: ContinuousClock.Instant = .now) -> Bool {
        guard pending == id, epoch == self.epoch, now < deadline else { return false }
        switch (phase,next) {
        case (.captured,.inspecting), (.inspecting,.validating), (.replacingPlain,.validating): break
        case (.awaitingDecision,.validating): mayReplace = true
        case (.validating,.replacingPlain):
            guard mayReplace else { return false }
            mayReplace = false
        case (.inspecting,.awaitingDecision): deadline = now + .seconds(20)
        case (.validating,.replaying): deadline = min(deadline,now + .milliseconds(300))
        case (.validating,.finished), (.replaying,.finished): pending = nil
        default: return false
        }
        phase = next
        return true
    }

    mutating func validatePlainFallback(_ id: UInt64, epoch: UInt64) -> Bool {
        guard phase == .inspecting, advance(id,.validating,epoch:epoch) else { return false }
        mayReplace = true
        return true
    }

    mutating func consume(_ id: UInt64, epoch: UInt64, expected: Int64, tag: Int64, sameVersion: Bool) -> Bool {
        guard phase == .replaying, expected == tag, sameVersion else { return false }
        return advance(id,.finished,epoch:epoch)
    }

    mutating func cancel() {
        guard pending != nil else { return }
        phase = .cancelled
        pending = nil
    }
    func valid(_ ticket: UInt64, sameProcess: Bool, sameWindow: Bool, sameFocus: Bool,
               sameClipboard: Bool, trusted: Bool, tapEnabled: Bool) -> Bool {
        pending == ticket && sameProcess && sameWindow && sameFocus && sameClipboard && trusted && tapEnabled
    }
}

struct PasteOutcome {
    private(set) var heldSecret: String?
    mutating func hold(_ finding: Finding) {
        heldSecret = finding.verdict == .block ? finding.category : nil
    }
    mutating func end(released: Bool) -> String? {
        defer { heldSecret = nil }
        return released ? nil : heldSecret
    }
}

enum GuardStatus: String {
    case paused = "Protection paused"
    case unavailable = "Not checking ⌘V"
    case outside = "Outside selected apps"
    case secureInput = "Secure input hides ⌘V"
    case permission = "App permission required"
    case unverified = "Unable to verify field"
    case ready = "Ready to check ⌘V"

    /// Secure input matters only where SafeEye should check a paste: while it is
    /// on, macOS withholds keystrokes from event taps.
    static func resolve(enabled: Bool, live: Bool, selected: Bool, secureInput: Bool = false,
                        verified: Bool, targetAllowed: Bool = true) -> Self {
        guard enabled else { return .paused }
        guard live else { return .unavailable }
        guard selected else { return .outside }
        guard !secureInput else { return .secureInput }
        guard targetAllowed else { return .permission }
        return verified ? .ready : .unverified
    }

    /// The states in which a ⌘V in a selected app may reach it unchecked.
    var unprotected: Bool { self == .unavailable || self == .secureInput }
}

/// macOS disables an event tap whose callback is too slow and after some input.
/// Protection must come back by itself: re-enable the taps at once, reinstall
/// when that does not take, and only wait when access itself is gone.
enum TapRecovery {
    enum Action: Equatable { case none, reenable, reinstall, stop }
    static func check(enabled: Bool, suspended: Bool, authorized: Bool, active: Bool,
                      live: Bool, endpointLive: Bool?, retry: Bool) -> Action {
        guard enabled, !suspended else { return .none }
        guard authorized else { return active ? .stop : .none }
        if active { return live && endpointLive != false ? .none : .reenable }
        return retry ? .reinstall : .none
    }
}

enum FocusRecovery {
    static func delay(at attempt: Int, sameProcess: Bool, pending: Bool) -> Duration? {
        let backoff = [150,450,1200]
        guard sameProcess, !pending, backoff.indices.contains(attempt) else { return nil }
        return .milliseconds(backoff[attempt])
    }
}
