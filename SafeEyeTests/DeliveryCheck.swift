/// A fresh receiver reports only delivery outcomes through a private pipe.
struct DeliveryCheck {
    enum Event: UInt8 {
        case ordinary = 1, unexpected, blocked
    }
    private static let expected: [Event] = [.ordinary, .blocked, .ordinary]
    private var next = 0
    var progress: Int { next }
    private(set) var failed = false
    var complete: Bool { !failed && next == Self.expected.count }
    var summary: String {
        if failed { return "Unexpected result · restart test" }
        if complete { return "Two ordinary deliveries · one block · no other deliveries" }
        return "Receiver sequence · \(next) of 3"
    }
    mutating func record(_ event: Event) {
        guard !failed, next < Self.expected.count, event == Self.expected[next] else {
            failed = true
            return
        }
        next += 1
    }
}
