import AppKit
import CryptoKit

@main
struct ClipboardChecks {
    @MainActor static func main() async throws {
        let v = Protected(key: SymmetricKey(size: .bits256))
        let secret = "pushover_token=" + String(repeating: "aB3",count:10)
        let plain = Data("safe".utf8)
        let token = Data(secret.utf8)
        let cases: [(String, [[String:Data]], Verdict)] = [
            ("plain", [["public.utf8-plain-text":plain]], .allow),
            ("unicode", [["public.utf8-plain-text":Data("😄\nłąka".utf8)]], .allow),
            ("pushover", [["public.utf8-plain-text":token]], .block),
            ("html mismatch", [["public.utf8-plain-text":plain,"public.html":Data("<p>\(secret)</p>".utf8)]], .block),
            ("html raw", [["public.html":plain]], .review),
            ("rtf raw", [["public.rtf":plain]], .review),
            ("rtf secret", [["public.rtf":token]], .block),
            ("image", [["public.png":plain]], .review),
            ("mixed", [["public.png":plain,"public.utf8-plain-text":plain]], .review),
            ("unsupported with block", [["public.png":plain,"public.utf8-plain-text":token]], .block),
            ("second item", [["public.utf8-plain-text":plain],["public.utf8-plain-text":token]], .block),
            ("multiple plain", [["public.utf8-plain-text":plain],["public.utf8-plain-text":plain]], .allow),
            ("broken UTF8", [["public.utf8-plain-text":Data([255])]], .review),
            ("UTF16", [["public.utf16-external-plain-text":secret.data(using:.utf16)!]], .block),
            ("UTF16 missing BOM", [["public.utf16-external-plain-text":secret.data(using:.utf16LittleEndian)!]], .review),
            ("UTF16 wrong BOM", [["public.utf16-plain-text":Data([254,255]) + secret.data(using:.utf16BigEndian)!]], .review),
            ("plain mismatch", [["public.utf8-plain-text":plain,"public.utf16-external-plain-text":"other".data(using:.utf16)!]], .review),
            ("empty items", [], .review),
            ("limit", [["public.utf8-plain-text":Data(count:1048577)]], .review)
        ]
        for (name,items,result) in cases {
            let got = await ClipboardSnapshot(version:1,items:items).inspect(vault:v,ai:false)
            if got?.verdict != result { print("FAIL",name, String(describing:got?.verdict)); exit(1) }
        }
        let base = ClipboardSnapshot(version:1,items:cases[0].1)
        precondition(base.stamp != ClipboardSnapshot(version:2,items:cases[0].1).stamp)
        precondition(base.stamp != ClipboardSnapshot(version:1,items:cases[2].1).stamp)
        precondition(base.stamp != ClipboardSnapshot(version:1,items:cases[4].1).stamp)
        print("PASS 19 clipboard policies + generation, payload and format drift")
        if CommandLine.arguments.contains("--native") {
            let pb = NSPasteboard.withUniqueName()
            defer { pb.releaseGlobally() }
            let item = NSPasteboardItem()
            item.setData(plain, forType:.string)
            item.setData(Data("<p>\(secret)</p>".utf8), forType:.html)
            precondition(pb.writeObjects([item]))
            let old = Scanner.scan(pb.string(forType:.string)!,vault:v)
            let snap = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
            let new = await snap.inspect(vault:v,ai:false)
            precondition(old.verdict == .allow && new?.verdict == .block)
            pb.clearContents()
            precondition((try? ClipboardSnapshot.capture(pb,version:snap.stamp.version)) == nil)
            print("PASS private NSPasteboard HTML + plain legacy allow, new block, change cancelled")
        }
    }
}
