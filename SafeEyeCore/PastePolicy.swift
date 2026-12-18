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
    case unavailable = "Protection unavailable"
    case outside = "Outside selected apps"
    case unverified = "Unable to verify field"
    case ready = "Ready to check ⌘V"

    static func resolve(enabled: Bool, live: Bool, selected: Bool, verified: Bool) -> Self {
        guard enabled else { return .paused }
        guard live else { return .unavailable }
        guard selected else { return .outside }
        return verified ? .ready : .unverified
    }
}

enum FocusRecovery {
    static func delay(at attempt: Int, sameProcess: Bool, pending: Bool) -> Duration? {
        let backoff = [150,450,1200]
        guard sameProcess, !pending, backoff.indices.contains(attempt) else { return nil }
        return .milliseconds(backoff[attempt])
    }
}
