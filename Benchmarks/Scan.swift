import Foundation
import CryptoKit

@main
struct Measurement {
    static func main() throws {
        var vault = Protected(key: SymmetricKey(size: .bits256))
        let text = String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. ", count: 200)
        let sample = String(text.prefix(10240))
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
    }
}
