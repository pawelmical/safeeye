import Foundation
import CryptoKit

@main
struct Measurement {
    static func measure(_ label: String, _ sample: String, _ vault: Protected, samples: Int = 50) -> String {
        var timings = [Double]()
        var verdict = Verdict.allow
        for iteration in 0..<(samples + 5) {
            let t = DispatchTime.now().uptimeNanoseconds
            let result = Scanner.scan(sample, vault: vault)
            let elapsed = DispatchTime.now().uptimeNanoseconds - t
            verdict = result.verdict
            if iteration >= 5 { timings.append(Double(elapsed) / 1e6) }
        }
        timings.sort()
        let median = timings.count % 2 == 0
            ? (timings[timings.count / 2 - 1] + timings[timings.count / 2]) / 2 : timings[timings.count / 2]
        let p95 = timings[Int((0.95 * Double(timings.count)).rounded(.up)) - 1]
        return String(format: "%@ · %@ · median %.3f ms · p95 %.3f ms", label, "\(verdict)", median, p95)
    }

    static func main() throws {
        var vault = Protected(key: SymmetricKey(size: .bits256))
        let text = String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. ", count: 200)
        let sample = String(text.prefix(10240))
        // Unchanged baseline rows: 10 KiB prose with zero and one registered value.
        for size in 0...1 {
            if size > 0 { try vault.add("synthetic-protected-value") }
            var timings = [Double]()
            for iteration in 0..<55 {
                let t = DispatchTime.now().uptimeNanoseconds
                let result = Scanner.scan(sample, vault: vault)
                let elapsed = DispatchTime.now().uptimeNanoseconds - t
                precondition(result.verdict == .allow)
                if iteration >= 5 { timings.append(Double(elapsed) / 1e6) }
            }
            timings.sort()
            print(String(format: "10 KiB · %d registered · median %.3f ms · p95 %.3f ms", size,
                         (timings[24] + timings[25]) / 2, timings[47]))
        }
        guard CommandLine.arguments.contains("--sizes") else { return }
        // Size sweep without registered values. Source code contains harmless
        // credential-named declarations, so verdicts are reported alongside timings.
        let empty = Protected(key: SymmetricKey(size: .bits256))
        let prose = String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. ", count: 20_000)
        let unit = """
        struct Client {
            let token: String
            var password: String?
            let requestID = "3f2b8c1e-9d4a-4f6b-8e2c-1a7d5b9c0e3f"
            func load() -> String? { ProcessInfo.processInfo.environment["TOKEN"] }
            // Refresh the session before the deadline expires.
            func refresh(after interval: Duration) async throws { try await Task.sleep(for: interval) }
        }

        """
        let source = String(repeating: unit, count: 1_048_576 / unit.utf8.count + 1)
        for (name, size) in [("1 KiB", 1024), ("10 KiB", 10_240), ("100 KiB", 102_400), ("1000 KiB", 1_024_000)] {
            let count = size >= 1_024_000 ? 15 : 50
            print(measure("prose " + name, String(prose.prefix(size)), empty, samples: count))
            print(measure("source " + name, String(source.prefix(size)), empty, samples: count))
        }
    }
}
