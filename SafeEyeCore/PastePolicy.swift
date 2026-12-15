struct PastePolicy {
    private(set) var pending: UInt64?
    private var generation: UInt64 = 0

    mutating func begin(repeated: Bool) -> UInt64? {
        guard pending == nil, !repeated else { return nil }
        generation &+= 1
        pending = generation
        return generation
    }
    mutating func cancel() { pending = nil }
    func valid(_ ticket: UInt64, sameProcess: Bool, sameWindow: Bool, sameFocus: Bool,
               sameClipboard: Bool, trusted: Bool, tapEnabled: Bool) -> Bool {
        pending == ticket && sameProcess && sameWindow && sameFocus && sameClipboard && trusted && tapEnabled
    }
}
