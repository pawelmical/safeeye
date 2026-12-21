import AppKit
import CryptoKit
import LinkPresentation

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
            ("image", [["public.png":plain]], .allow),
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
            if got?.finding.verdict != result { print("FAIL",name, String(describing:got?.finding.verdict)); exit(1) }
        }
        let base = ClipboardSnapshot(version:1,items:cases[0].1)
        let safeFormat = ["public.utf8-plain-text":plain,"public.html":Data("<span class=\"theme-dark\">safe</span>".utf8)]
        let alternative = ClipboardSnapshot(version:10,items:[safeFormat])
        let fallback = await alternative.inspect(vault:v,ai:false)
        precondition(fallback?.automaticDelivery(stripFormatting:false) == .ask)
        precondition(fallback?.automaticDelivery(stripFormatting:true) == .plain(alternative.stamp))
        let file = Data("file:///synthetic.txt".utf8)
        for extra in ["public.html","public.rtf","com.apple.webarchive"] {
            let item = ["public.utf8-plain-text":file,"public.url":file,extra:Data("<unknown/>".utf8)]
            let snap = ClipboardSnapshot(version:1,items:[item])
            let decision = await snap.inspect(vault:v,ai:false)
            guard decision?.automaticDelivery(stripFormatting:true) == .ask,
                  decision?.plainCopy == snap.stamp else {
                print("FAIL unverifiable URL with",extra); exit(1)
            }
        }
        print("PASS unverifiable URL always requires a decision")
        let ordinary = await base.inspect(vault:v,ai:false)
        precondition(ordinary?.automaticDelivery(stripFormatting:true) == .original)
        for entry in [
            ["public.utf8-plain-text":token],
            ["public.html":Data("<p>other</p>".utf8)],
            ["public.html":Data("<div hidden>\(secret)</div>".utf8)],
            ["public.html":Data("<span style=\"color:#222\">other</span>".utf8)],
            ["public.utf8-plain-text":Data("password=changeme".utf8)],
            ["public.rtf":Data(#"{\rtf1\ansi different}"#.utf8)],
            ["public.utf16-plain-text":Data([1])],
            ["public.png":Data([1])],
            ["org.nspasteboard.ConcealedType":Data()],
            ["org.chromium.internal.source-rfh-token":Data([1])]
        ] {
            let snap = ClipboardSnapshot(version:10,items:[safeFormat.merging(entry){ _,new in new }])
            let result = await snap.inspect(vault:v,ai:false)
            precondition(result?.automaticDelivery(stripFormatting:true) == .ask)
        }
        print("PASS automatic delivery, opt-out and protected alternatives")
        precondition(base.stamp != ClipboardSnapshot(version:2,items:cases[0].1).stamp)
        precondition(base.stamp != ClipboardSnapshot(version:1,items:cases[2].1).stamp)
        precondition(base.stamp != ClipboardSnapshot(version:1,items:cases[4].1).stamp)
        print("PASS 19 clipboard policies + generation, payload and format drift")
        let pixels = Data([137,80,78,71])
        for (name,items,allowed) in [
            ("png", [["public.png":pixels]], true),
            ("tiff and png", [["public.tiff":pixels,"public.png":pixels]], true),
            ("legacy png name", [["Apple PNG pasteboard type":pixels]], true),
            ("legacy tiff name", [["NeXT TIFF v4.0 pasteboard type":pixels]], true),
            ("two images", [["public.jpeg":pixels],["public.heic":pixels]], true),
            ("unread image bytes", [["public.png":Data()]], true),
            ("svg", [["public.svg-image":Data("<svg/>".utf8)]], false),
            ("pdf", [["com.adobe.pdf":pixels]], false),
            ("file", [["public.file-url":Data("file:///tmp/a".utf8)]], false),
            ("image and text", [["public.png":pixels,"public.utf8-plain-text":plain]], false),
            ("image and html", [["public.png":pixels,"public.html":Data("<img src=\"a.png\">".utf8)]], false),
            ("image and concealed", [["public.png":pixels,"org.nspasteboard.ConcealedType":Data()]], false),
            ("image and opaque", [["public.png":pixels,"org.example.extra":Data()]], false),
            ("image and source", [["public.png":pixels,"org.chromium.source-url":Data("https://example.com".utf8)]], false),
            ("image item and text item", [["public.png":pixels],["public.utf8-plain-text":plain]], false),
            ("empty item", [[:]], false)
        ] as [(String,[[String:Data]],Bool)] {
            let snap = ClipboardSnapshot(version:5,items:items)
            let result = await snap.inspect(vault:v,ai:false)
            let delivered = result?.automaticDelivery(stripFormatting:false) == .original
                && result?.automaticDelivery(stripFormatting:true) == .original
            if delivered != allowed || (allowed && (result?.source != .image || !snap.stamp.canReplay)) {
                print("FAIL image", name); exit(1)
            }
        }
        let tokenBeside = await ClipboardSnapshot(version:5,items:[["public.png":pixels],["public.utf8-plain-text":token]])
            .inspect(vault:v,ai:false)
        precondition(tokenBeside?.finding.verdict == .block && tokenBeside?.original == false)
        let png = ClipboardSnapshot(version:5,items:[["public.png":pixels]]).stamp
        precondition(png != ClipboardSnapshot(version:6,items:[["public.png":pixels]]).stamp)
        precondition(png != ClipboardSnapshot(version:5,items:[["public.tiff":pixels]]).stamp)
        print("PASS 16 image-only clipboard rules, credential beside an image and stamp drift")
        // Safari puts a keyed archive of the page preview beside a copied link.
        func preview(_ title: String, summary: String = "Summary", url: String = "https://example.invalid/docs") -> Data {
            let root: [String:Any] = ["$archiver":"NSKeyedArchiver","$version":100000,"$top":["root":1],
                "$objects":["$null",["title":title],url,summary,["NS.data":pixels]]]
            return try! PropertyListSerialization.data(fromPropertyList:root,format:.binary,options:0)
        }
        let link = Data("https://example.invalid/docs".utf8)
        let lp = "com.apple.linkpresentation.metadata", remote = "com.apple.is-remote-clipboard"
        let other = (try? PropertyListSerialization.data(fromPropertyList:["$archiver":"Other","$objects":["a"]],
                                                         format:.binary,options:0)) ?? Data()
        for (name,items,expected) in [
            ("safari link", [["public.utf8-plain-text":link,"public.url":link,lp:preview("Docs")]], Verdict.allow),
            ("preview title secret", [["public.utf8-plain-text":link,"public.url":link,lp:preview(secret)]], .block),
            ("preview summary secret", [["public.utf8-plain-text":link,"public.url":link,lp:preview("Docs",summary:secret)]], .block),
            ("preview credential URL", [["public.utf8-plain-text":link,"public.url":link,
                                         lp:preview("Docs",url:"https://user:synthetic@example.invalid")]], .block),
            ("preview without URL", [["public.utf8-plain-text":plain,lp:preview("Docs")]], .review),
            ("preview not archive", [["public.utf8-plain-text":link,"public.url":link,lp:plain]], .review),
            ("preview unread", [["public.utf8-plain-text":link,"public.url":link,lp:Data()]], .review),
            ("preview other archiver", [["public.utf8-plain-text":link,"public.url":link,lp:other]], .review),
            ("universal text", [["public.utf8-plain-text":plain,"public.text":plain,remote:Data()]], .allow),
            ("universal secret", [["public.utf8-plain-text":token,"public.text":token,remote:Data()]], .block),
            ("universal differing text", [["public.utf8-plain-text":plain,"public.text":link,remote:Data()]], .review),
            ("generic text alone", [["public.text":plain]], .review),
            ("nonempty marker", [["public.utf8-plain-text":plain,remote:plain]], .review),
            ("marker alone", [[remote:Data()]], .review),
            ("universal image", [["public.png":pixels,remote:Data()]], .allow),
            ("universal link", [["public.utf8-plain-text":link,"public.url":link,"public.text":link,lp:preview("Docs"),remote:Data()]], .allow)
        ] as [(String,[[String:Data]],Verdict)] {
            let snap = ClipboardSnapshot(version:7,items:items)
            let result = await snap.inspect(vault:v,ai:false)
            let delivered = result?.automaticDelivery(stripFormatting:false) == .original
            if result?.finding.verdict != expected || delivered != (expected == .allow)
                || (expected == .allow && !snap.stamp.canReplay) {
                print("FAIL link preview or remote text", name); exit(1)
            }
        }
        let previewStamp = ClipboardSnapshot(version:7,items:[["public.url":link,lp:preview("Docs")]]).stamp
        precondition(previewStamp != ClipboardSnapshot(version:7,items:[["public.url":link,lp:preview("Other")]]).stamp)
        print("PASS 16 link preview and Universal Clipboard rules with preview drift")
        var failures = 0
        func check(_ name: String, _ formats: [String:Data], _ expected: Verdict, replay: Bool = true) async {
            let snap = ClipboardSnapshot(version:1,items:[formats])
            let result = await snap.inspect(vault:v,ai:false)
            if expected != .review && result?.plainCopy != nil {
                failures += 1
                print("FAIL unexpected copy action",name)
            }
            if result?.finding.verdict != expected || replay != snap.stamp.canReplay {
                failures += 1
                print("FAIL",name,String(describing:result?.finding.verdict),"replay",snap.stamp.canReplay)
            }
        }
        let urlKey = "org.chromium.source-url", frameKey = "org.chromium.internal.source-rfh-token"
        let origin = "https://claude.ai/chat/00000000-0000-4000-8000-000000000001"
        let frame = Data([20,0,0,0,42,0,0,0]) + Data(128...143)
        let pair = ["public.utf8-plain-text":plain,"public.html":Data("<p dir=\"ltr\">safe</p>".utf8),
                    urlKey:Data(origin.utf8),frameKey:frame]
        await check("chromium pair",pair,.allow)
        for bad in [Data(),frame.dropLast(),Data(count:24),frame+Data([1]),Data(repeating:65,count:24)] {
            var item = pair
            item[frameKey] = bad
            await check("malformed frame",item,.review,replay:false)
        }
        for key in [urlKey,frameKey,"public.utf8-plain-text","public.html"] {
            var item = pair
            item[key] = nil
            await check("incomplete chromium pair",item,.review,replay:false)
        }
        for path in [origin+"?"+secret, "https://host.invalid/?"+secret] {
            var item = pair
            item[urlKey] = Data(path.utf8)
            await check("source credential",item,.block,replay:false)
        }
        var foreign = pair
        foreign[urlKey] = Data(origin.replacingOccurrences(of:"claude.ai",with:"claude.ai.invalid").utf8)
        await check("different origin",foreign,.review,replay:false)
        var changed = pair
        changed[frameKey] = frame.dropLast() + Data([99])
        precondition(ClipboardSnapshot(version:1,items:[pair]).stamp != ClipboardSnapshot(version:1,items:[changed]).stamp)
        for value in ["SafeEye test", "Zażółć 😀\nDrugi wiersz", "let x = { 1 }", secret] {
            let a = NSAttributedString(string:value,attributes:[.font:NSFont.systemFont(ofSize:13)])
            let rtf = try a.data(from:NSRange(location:0,length:a.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
            await check("AppKit triple",["public.rtf":rtf,"public.utf8-plain-text":Data(value.utf8),
                "public.utf16-external-plain-text":value.data(using:.utf16)!],value == secret ? .block : .allow)
        }
        for raw in [#"{\rtf1\ansi other}"#, #"{\rtf1\ansi safe"#, #"{\rtf1\ansi safe{\object}}"#,
                    #"{\rtf1\ansi safe{\field{\*\fldinst INCLUDEPICTURE "https://example.invalid"}}}"#,
                    #"{\rtf1\ansi safe{\*\unknown data}}"#, #"{\rtf1\ansi safe}tail"#] {
            await check("unsafe or divergent RTF",["public.utf8-plain-text":plain,"public.rtf":Data(raw.utf8)],.review)
        }
        let ligature = #"{\rtf1\ansi\CocoaLigature0 SafeEye test}"#
        await check("Cocoa ligature",["public.rtf":Data(ligature.utf8),
            "public.utf8-plain-text":Data("SafeEye test".utf8),
            "public.utf16-external-plain-text":"SafeEye test".data(using:.utf16)!],.allow)
        let hidden = #"{\rtf1\ansi pushov\b er_to\b0 ken=\#(String(repeating:"aB3",count:10))}"#
        await check("split RTF secret",["public.utf8-plain-text":plain,"public.rtf":Data(hidden.utf8)],.block)
        await check("opaque alongside plain",["public.utf8-plain-text":plain,"org.example.opaque":Data()],.review,replay:false)
        await check("opaque alongside secret",["public.utf8-plain-text":token,"org.example.opaque":Data()],.block,replay:false)
        let mixedSecret = ClipboardSnapshot(version:1,items:[["public.utf8-plain-text":token,"org.example.opaque":Data()]])
        let markupWarning = ClipboardSnapshot(version:1,items:[["public.utf8-plain-text":plain,
            "public.html":Data("<div data-token=\"word\">safe</div>".utf8)]])
        let extraOnly = await markupWarning.inspect(vault:v,ai:false)
        guard let extraOnly, !extraOnly.original, extraOnly.finding.verdict == .block,
              extraOnly.plainCopy == nil, extraOnly.sensitivePaste == nil,
              extraOnly.textOnlyPaste == markupWarning.stamp else {
            print("FAIL only Cancel when unverified markup triggers the warning")
            exit(1)
        }
        let explicit = await mixedSecret.inspect(vault:v,ai:false)
        precondition(explicit?.finding.verdict == .block && explicit?.original == false
                     && explicit?.plainCopy == nil && explicit?.sensitivePaste == mixedSecret.stamp)
        // Only a privacy marker, undecodable text or several items remove the
        // explicit plain text action. A known conflict or a history marker does not.
        for (index,(formats,sensitive,textOnly)) in ([
            (["public.utf8-plain-text":token,"org.nspasteboard.ConcealedType":Data()], false, false),
            (["public.utf8-plain-text":token,"org.nspasteboard.TransientType":Data()], true, false),
            (["public.utf8-plain-text":token,"public.utf16-plain-text":Data([1])], false, false),
            (["public.utf8-plain-text":token,"public.html":Data("<b>other</b>".utf8),"org.example.extra":Data()], true, false),
            (["public.utf8-plain-text":plain,"public.html":token,"org.example.extra":Data()], false, true)
        ] as [([String:Data],Bool,Bool)]).enumerated() {
            let snap = ClipboardSnapshot(version:2,items:[formats])
            let decision = await snap.inspect(vault:v,ai:false)
            guard let decision, decision.finding.verdict == .block, decision.plainCopy == nil, !decision.original,
                  (decision.sensitivePaste == snap.stamp) == sensitive,
                  (decision.textOnlyPaste == snap.stamp) == textOnly else {
                print("FAIL restricted extraction",index,"original",decision?.original == true,
                      "sensitive",decision?.sensitivePaste != nil)
                exit(1)
            }
        }
        let multi = ClipboardSnapshot(version:3,items:[["public.utf8-plain-text":token],["org.other":Data()]])
        let multiple = await multi.inspect(vault:v,ai:false)
        precondition(multiple?.sensitivePaste == nil && multiple?.original == false)
        print("PASS separate sensitive approval and six restricted extractions")
        try await checkSafari(plain:plain, token:token, vault:v)
        for item in [
            ["public.utf8-plain-text":plain,"org.nspasteboard.ConcealedType":Data()],
            ["public.utf8-plain-text":Data("password=changeme".utf8),"org.example.extra":Data()],
            ["public.png":plain],
            ["public.utf8-plain-text":plain,"public.html":Data(secret.utf8),"org.example.extra":Data()]
        ] {
            let result = await ClipboardSnapshot(version:1,items:[item]).inspect(vault:v,ai:false)
            precondition(result != nil && result?.plainCopy == nil)
        }
        if failures > 0 { exit(1) }
        print("PASS AppKit RTF equivalents, rich divergence, split secret and opaque formats")
        guard CommandLine.arguments.contains("--native") else { return }
        do {
            try await checkNative(plain:plain, secret:secret, vault:v)
        } catch let failure as NativeFailure {
            print("FAIL native clipboard ·", failure.reason)
            exit(1)
        } catch {
            print("FAIL native clipboard · could not capture a stable snapshot")
            exit(1)
        }
    }

    private struct NativeFailure: Error {
        let reason: String
    }

    @MainActor private static func checkNative(plain: Data, secret: String, vault: Protected) async throws {
        func require(_ passed: Bool, _ reason: String) throws {
            if !passed { throw NativeFailure(reason:reason) }
        }

        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        let item = NSPasteboardItem()
        try require(item.setData(plain, forType:.string), "could not prepare text fixture")
        try require(item.setData(Data("<p>\(secret)</p>".utf8), forType:.html), "could not prepare HTML fixture")
        try require(pb.writeObjects([item]), "private pasteboard write failed. Run sh scripts/check-stage-a.sh in a logged-in macOS GUI session with pasteboard access.")
        guard let text = pb.string(forType:.string) else {
            throw NativeFailure(reason:"could not read text fixture")
        }
        let old = Scanner.scan(text,vault:vault)
        let snap = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        let new = await snap.inspect(vault:vault,ai:false)
        try require(old.verdict == .allow && new?.finding.verdict == .block, "HTML secret was not isolated from plain control")
        pb.clearContents()
        do {
            _ = try ClipboardSnapshot.capture(pb,version:snap.stamp.version)
            throw NativeFailure(reason:"accepted a stale generation")
        } catch ClipboardSnapshot.Failure.changed { }
        print("PASS private NSPasteboard HTML + plain legacy allow, new block, change cancelled")

        let urlItem = NSPasteboardItem()
        let file = Data("file:///synthetic.txt".utf8)
        try require(urlItem.setData(file,forType:.string) && urlItem.setData(file,forType:.URL) &&
                    urlItem.setData(Data("<unknown/>".utf8),forType:.html) && pb.writeObjects([urlItem]),
                    "invalid URL fixture setup")
        let withURL = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        let urlDecision = await withURL.inspect(vault:vault,ai:false)
        try require(urlDecision?.automaticDelivery(stripFormatting:true) == .ask &&
                    pb.changeCount == withURL.stamp.version, "unexpected fallback for unverifiable URL")
        pb.clearContents()
        print("PASS private NSPasteboard unverifiable URL with unsupported HTML")

        let picture = NSImage(size:NSSize(width:2,height:2))
        picture.lockFocus(); NSColor.systemRed.setFill(); NSRect(x:0,y:0,width:2,height:2).fill(); picture.unlockFocus()
        pb.clearContents()
        try require(pb.writeObjects([picture]), "image fixture unavailable")
        let shot = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        let shown = await shot.inspect(vault:vault,ai:false)
        try require(shown?.automaticDelivery(stripFormatting:true) == .original && shown?.source == .image,
                    "AppKit image was not delivered")
        try require((try? ClipboardSnapshot.capture(pb,version:shot.stamp.version))?.stamp == shot.stamp,
                    "image stamp unstable")
        try require(pb.setString(secret,forType:.string), "could not add text beside image")
        let beside = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        try require(await beside.inspect(vault:vault,ai:false)?.finding.verdict == .block, "text beside image not scanned")
        pb.clearContents()
        print("PASS private NSPasteboard AppKit image delivered, stable stamp, text beside it blocked")

        for change in [true,false] {
            let styled = NSPasteboardItem()
            try require(styled.setData(plain,forType:.string) &&
                        styled.setString("<span class=\"theme-dark\">safe</span>",forType:.html)
                        && pb.writeObjects([styled]), "format fixture unavailable")
            let snapshot = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
            let result = await snapshot.inspect(vault:vault,ai:false)
            guard case .plain(let approved) = result?.automaticDelivery(stripFormatting:true) else {
                throw NativeFailure(reason:"missing plain authorization")
            }
            if change {
                pb.clearContents()
                try require(pb.setString("new",forType:.string),"could not change clipboard")
            }
            let replaced = snapshot.replaceWithPlain(on:pb,authorized:approved)
            try require((replaced != nil) == !change && pb.string(forType:.string) == (change ? "new" : "safe")
                        && pb.pasteboardItems?.first?.types == [.string], "unexpected automatic replacement")
            try require(snapshot.replaceWithPlain(on:pb,authorized:approved) == nil,"stale replacement allowed")
            pb.clearContents()
        }
        print("PASS checked text only, changed clipboard preserved and stale approval rejected")

        let smart = NSPasteboard.PasteboardType("NeXT smart paste pasteboard type")
        for payload in [Data(), Data([1])] {
            let html = Data(#"<span style="white-space: pre-wrap;">safe</span>"#.utf8)
            // AppKit translates legacy type names to UTIs on the item.
            pb.declareTypes([.string,.html,smart],owner:nil)
            try require(pb.setData(plain,forType:.string) && pb.setData(html,forType:.html)
                        && pb.setData(payload,forType:smart), "smart fixture setup failed")
            let snapshot = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
            let result = await snapshot.inspect(vault:vault,ai:false)
            try require(result?.finding.verdict == (payload.isEmpty ? .allow : .review)
                        && snapshot.stamp.canReplay == payload.isEmpty, "unexpected smart paste decision")
            pb.clearContents()
        }
        print("PASS private NSPasteboard styled text with empty vs populated smart hint")
        let mixed = NSPasteboardItem()
        try require(mixed.setData(plain,forType:.string), "could not prepare mixed text")
        try require(mixed.setData(Data([1]),forType:.init("org.example.opaque")), "could not prepare opaque type")
        try require(pb.writeObjects([mixed]), "mixed pasteboard write failed")
        let restricted = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        let decision = await restricted.inspect(vault:vault,ai:false)
        try require(decision?.finding.verdict == .review && !restricted.stamp.canReplay, "opaque format did not restrict replay")
        try require(pb.changeCount == restricted.stamp.version, "inspection changed the pasteboard")
        try require(!restricted.copyPlain(to:pb,authorized:nil), "copy without authorization")
        try require(!restricted.copyPlain(to:pb,authorized:snap.stamp), "copy with stale authorization")
        let current = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        let replacement = current.replaceWithPlain(on:pb,authorized:decision?.plainCopy)
        try require(replacement != nil && replacement?.version != restricted.stamp.version, "authorized plain copy failed")
        try require(pb.pasteboardItems?.first?.types == [.string], "unexpected types after plain copy")
        let clean = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        try require(replacement == clean.stamp && clean.stamp.canReplay, "replacement stamp mismatch")
        try require(!current.copyPlain(to:pb,authorized:decision?.plainCopy), "reused plain approval")
        let checked = await clean.inspect(vault:vault,ai:false)
        try require(checked?.finding.verdict == .allow && clean.stamp.canReplay, "plain copy did not pass rescan")
        try require(pb.data(forType:.string) == plain, "plain copy changed the text")
        pb.clearContents()
        try require(pb.setString("Changed",forType:.string), "replacement write failed")
        try require(!current.copyPlain(to:pb,authorized:decision?.plainCopy), "stale copy succeeded")
        try require(pb.string(forType:.string) == "Changed", "replacement was overwritten")
        print("PASS explicit plain copy, clean rescan, stale approval and changed clipboard refusal")
        for secretLink in [false,true] {
            let link = "https://example.invalid/docs" + (secretLink ? "?" + secret : "")
            let rich = NSPasteboardItem()
            try require(rich.setString(link,forType:.URL) && rich.setString("Documentation",forType:.init("public.url-name"))
                        && rich.setString(link,forType:.string), "prepare native URL")
            pb.clearContents()
            try require(pb.writeObjects([rich]), "write native URL")
            let captured = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
            let result = await captured.inspect(vault:vault,ai:false)
            try require(result?.finding.verdict == (secretLink ? .block : .allow), "native URL verdict")
            try require(result?.original == true && result?.plainCopy == nil, "native URL action")
        }
        print("PASS native URL, label and plain alternatives")
        for secretTitle in [false,true] {
            let link = "https://example.invalid/docs"
            let metadata = LPLinkMetadata()
            metadata.url = URL(string:link)
            metadata.originalURL = metadata.url
            metadata.title = secretTitle ? secret : "Documentation"
            let archive = try NSKeyedArchiver.archivedData(withRootObject:metadata,requiringSecureCoding:true)
            let rich = NSPasteboardItem()
            try require(rich.setString(link,forType:.string) && rich.setString(link,forType:.URL)
                        && rich.setData(archive,forType:.init("com.apple.linkpresentation.metadata")), "prepare link preview")
            pb.clearContents()
            try require(pb.writeObjects([rich]), "write link preview")
            let captured = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
            let result = await captured.inspect(vault:vault,ai:false)
            try require(result?.finding.verdict == (secretTitle ? .block : .allow), "link preview verdict")
            try require(secretTitle || result?.automaticDelivery(stripFormatting:false) == .original, "link preview delivery")
        }
        print("PASS private NSPasteboard LinkPresentation archive scanned, clean link delivered")
        // TextEdit-style rich text with an attachment adds a flat RTFD copy.
        let editor = NSTextView(frame:NSRect(x:0,y:0,width:300,height:100))
        let body = NSMutableAttributedString(string:"before ")
        body.append(NSAttributedString(attachment:NSTextAttachment(data:Data("note".utf8),ofType:"public.plain-text")))
        body.append(NSAttributedString(string:" after"))
        editor.textStorage?.setAttributedString(body)
        editor.selectAll(nil)
        pb.clearContents()
        try require(editor.writeSelection(to:pb,types:editor.writablePasteboardTypes), "write rich text selection")
        try require(pb.pasteboardItems?.first?.types.contains(.init("com.apple.flat-rtfd")) == true, "no flat RTFD copy")
        let attached = try ClipboardSnapshot.capture(pb,version:pb.changeCount)
        let delivery = await attached.inspect(vault:vault,ai:false)
        // AppKit leaves the attachment character out of the UTF-16 copy only.
        try require(delivery?.original == false && delivery?.plainCopy == attached.stamp
                    && delivery?.automaticDelivery(stripFormatting:true) == .ask,
                    "rich text with an attachment offered no checked plain text")
        print("PASS private NSPasteboard AppKit attachment: flat RTFD never replayed, checked plain text offered")
    }

    /// Recorded from a WKWebView selection of a synthetic page on macOS 26. Safari
    /// writes the same six types. The web archive and custom data are never read.
    private static func checkSafari(plain: Data, token: Data, vault: Protected) async throws {
        let html = #"""
<head><meta charset="UTF-8"></head><p style="caret-color: rgb(0, 0, 0); color: rgb(0, 0, 0); font-family: -webkit-standard; font-size: medium; font-style: normal; font-variant-caps: normal; font-weight: 400; letter-spacing: normal; orphans: 2; text-align: start; text-indent: 0px; text-transform: none; white-space: normal; widows: 2; word-spacing: 0px; -webkit-text-stroke-width: 0px; text-decoration: none;">Hello<span class="Apple-converted-space"> </span><b>world</b>.</p><ul style="caret-color: rgb(0, 0, 0); color: rgb(0, 0, 0); font-family: -webkit-standard; font-size: medium; font-style: normal; font-variant-caps: normal; font-weight: 400; letter-spacing: normal; orphans: 2; text-align: start; text-indent: 0px; text-transform: none; white-space: normal; widows: 2; word-spacing: 0px; -webkit-text-stroke-width: 0px; text-decoration: none;"><li>one</li><li>two<span class="Apple-converted-space"> </span><a href="https://example.invalid/docs">docs</a></li></ul>
"""#
        let rtf = #"""
{\rtf1\ansi\ansicpg1252\cocoartf2908
\cocoatextscaling0\cocoaplatform0{\fonttbl\f0\froman\fcharset0 Times-Roman;\f1\froman\fcharset0 Times-Bold;}
{\colortbl;\red255\green255\blue255;\red0\green0\blue0;\red0\green0\blue233;}
{\*\expandedcolortbl;;\cssrgb\c0\c0\c0;\cssrgb\c0\c0\c93333;}
{\*\listtable{\list\listtemplateid1\listhybrid{\listlevel\levelnfc23\levelnfcn23\leveljc0\leveljcn0\levelfollow0\levelstartat0\levelspace360\levelindent0{\*\levelmarker \{disc\}}{\leveltext\leveltemplateid1\'01\uc0\u8226 ;}{\levelnumbers;}\fi-360\li720\lin720 }{\listname ;}\listid1}}
{\*\listoverridetable{\listoverride\listid1\listoverridecount0\ls1}}
\deftab720
\pard\pardeftab720\sa320\partightenfactor0

\f0\fs32 \cf0 \expnd0\expndtw0\kerning0
\outl0\strokewidth0 \strokec2 Hello 
\f1\b world
\f0\b0 .\
\pard\tx220\tx720\pardeftab720\li720\fi-720\partightenfactor0
\ls1\ilvl0\cf0 \kerning1\expnd0\expndtw0 \outl0\strokewidth0 {\listtext	\uc0\u8226 	}\expnd0\expndtw0\kerning0
\outl0\strokewidth0 \strokec2 one\
\ls1\ilvl0\kerning1\expnd0\expndtw0 \outl0\strokewidth0 {\listtext	\uc0\u8226 	}\expnd0\expndtw0\kerning0
\outl0\strokewidth0 \strokec2 two {\field{\*\fldinst{HYPERLINK "https://example.invalid/docs"}}{\fldrslt \cf3 \ul \ulc3 \strokec3 docs}}}
"""#
        let text = "Hello world.\n\none\ntwo docs"
        func selection(_ text: String, html: String = html, extra: [String:Data] = [:]) -> [String:Data] {
            ["com.apple.webarchive":Data(),"com.apple.WebKit.custom-pasteboard-data":Data(),
             "public.rtf":Data(rtf.utf8),"public.html":Data(html.utf8),"public.utf8-plain-text":Data(text.utf8),
             "public.utf16-external-plain-text":text.data(using:.utf16)!].merging(extra) { _,new in new }
        }
        let secret = String(decoding:token,as:UTF8.self)
        for (name,item,verdict,automatic,action) in [
            ("selection", selection(text), Verdict.review, true, "plain"),
            ("rich text with attachment", ["com.apple.flat-rtfd":Data(),"public.rtf":Data(rtf.utf8),
                "public.utf8-plain-text":plain], .review, true, "plain"),
            ("simple HTML beside an archive", ["com.apple.webarchive":Data(),"public.utf8-plain-text":plain,
                "public.html":Data("<p>safe</p>".utf8)], .review, true, "plain"),
            ("secret in text", selection(text+" "+secret), .block, false, "sensitive"),
            ("secret only in markup", selection(text,html:html.replacingOccurrences(of:"docs</a>",with:"docs \(secret)</a>")),
                .block, false, "text only"),
            ("archive with unknown type", selection(text,extra:["org.example.extra":Data()]), .review, false, "plain"),
            ("archive with Chromium source", selection(text,extra:["org.chromium.source-url":Data("https://example.invalid".utf8)]),
                .review, false, "plain"),
            ("archive alone", ["com.apple.webarchive":Data()], .review, false, "none"),
            ("archive with concealed marker", selection(text,extra:["org.nspasteboard.ConcealedType":Data()]),
                .block, false, "none")
        ] as [(String,[String:Data],Verdict,Bool,String)] {
            let snap = ClipboardSnapshot(version:9,items:[item])
            guard let result = await snap.inspect(vault:vault,ai:false) else { print("FAIL Safari",name); exit(1) }
            let offered = result.textOnlyPaste == snap.stamp ? "text only" : result.sensitivePaste == snap.stamp ? "sensitive"
                : result.plainCopy == snap.stamp ? "plain" : result.original ? "original" : "none"
            let auto = result.automaticDelivery(stripFormatting:true) == .plain(snap.stamp)
            // A rich copy that was never read must never replay.
            if result.finding.verdict != verdict || auto != automatic || offered != action || result.original
                || result.automaticDelivery(stripFormatting:false) != .ask {
                print("FAIL Safari",name,result.finding.verdict,"auto",auto,"action",offered); exit(1)
            }
        }
        print("PASS 9 Safari and AppKit rich selections: plain text only, never the unread formats")
    }
}
