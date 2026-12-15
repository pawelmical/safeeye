@main
struct Check {
    static func main() {
        var count = 0
        func visit(_ events: [DeliveryCheck.Event]) {
            var run = DeliveryCheck()
            for event in events { run.record(event) }
            precondition(run.complete == (events == [.ordinary, .blocked, .ordinary]))
            count += 1
            if events.count < 4 {
                for event in [DeliveryCheck.Event.ordinary, .unexpected, .blocked] {
                    visit(events + [event])
                }
            }
        }
        visit([])
        print("Delivery accounting passed for \(count) sequences")
    }
}
