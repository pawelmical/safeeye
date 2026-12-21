import Foundation
import CryptoKit

@main
struct EverydayChecks {
    static func main() async throws {
        let v = Protected(key: SymmetricKey(size: .bits256))
        let plain = "public.utf8-plain-text", html = "public.html", url = "public.url"
        let base = "https://example.invalid/"
        let token = "pushover_token=" + String(repeating:"aB3",count:10)
        var total = 0, failed = 0, failures = [String:Int]()
        func check(_ family: String, _ id: Int, _ fields: [String:String], _ verdict: Verdict,
                   copy: Bool = false) async {
            let item = fields.mapValues { Data($0.utf8) }
            let snapshot = ClipboardSnapshot(version:1,items:[item])
            let result = await snapshot.inspect(vault:v,ai:false)
            total += 1
            if result?.finding.verdict != verdict || (result?.plainCopy != nil) != copy ||
                (verdict == .allow && (!snapshot.stamp.canReplay || result?.original != true)) ||
                (copy && result?.original != false) {
                failures[family,default:0] += 1
                failed += 1
                if failures[family] == 1 { print("FAIL",family,id,String(describing:result?.finding.verdict)) }
            }
        }
        let phrase = "Jak będzie wyglądać formularz? Pokaż przykładowy widok."
        for (index,style) in [
            "color: rgb(32, 32, 32);", "background-color: #222;", "color:#EFEFEF; background-color:rgba(0,0,0,0.8)",
            "white-space: pre-wrap; color: #eee; font-weight: 600;", "font-size: 14px; font-style: italic; color: white"
        ].enumerated() {
            let markup = "<p dir=\"ltr\"><span style=\"\(style)\">\(phrase)</span></p>"
            await check("colors",index,[plain:phrase,html:markup],.allow)
            await check("colors-secret",index,[plain:phrase,html:markup.replacingOccurrences(of:phrase,with:token)],.block)
            await check("colors-divergent",index,[plain:"other",html:markup],.review)
        }
        for (index,bad) in ["color:var(--private)", "background:url(https://example.invalid/x)",
                            "color:#fff\" onclick=\"alert(1)", "color: #fff; display: none", "color: #fff; /*x*/"].enumerated() {
            await check("active-style",index,[plain:"safe",html:"<span style=\"\(bad)\">safe</span>"],.review,
                        copy:true)
        }
        // Observed on an isolated NSPasteboard after declaring the legacy smart paste type.
        let smart = "dyn.ah62d4rv4gu8y63n2nuuhg5pbsm4ca6dbsr4gnkduqf31k3pcr7u1e3basv61a3k"
        let styled = "<meta charset='utf-8'><span style=\"white-space: pre-wrap;\">\(phrase)</span>"
        await check("styled",1,[plain:phrase,html:styled],.allow)
        await check("styled",2,[plain:phrase,html:"<span style=\"white-space: pre;\">\(phrase)</span>"],.allow)
        await check("styled",3,[plain:phrase,html:styled.replacingOccurrences(of:phrase,with:"other")],.review)
        await check("styled",4,[plain:phrase,html:styled.replacingOccurrences(of:phrase,with:token)],.block)
        await check("styled",5,[plain:phrase,html:styled.replacingOccurrences(of:"pre-wrap;",with:"pre-wrap; display:none;")],.review,copy:true)
        await check("smart",1,[plain:phrase,smart:""],.allow)
        await check("smart",2,[plain:phrase,smart:"",html:styled],.allow)
        await check("smart",3,[plain:token,smart:""],.block)
        await check("smart",4,[plain:phrase,smart:"x"],.review,copy:true)
        await check("smart",5,[smart:""],.review)
        await check("smart",6,[plain:phrase,smart:"","unknown":""],.review,copy:true)
        await check("smart",7,[plain:phrase,smart:"","org.nspasteboard.ConcealedType":""],.block)
        let paragraphs = "<meta charset='utf-8'><p dir=\"ltr\">Alfa</p>\n<p dir=\"ltr\">Beta</p>"
        let list = "<ol dir=\"ltr\"><li dir=\"auto\"><strong>Alfa</strong></li><li>Beta</li></ol>"
        await check("paragraphs",1,[plain:"Alfa\n\nBeta",html:paragraphs],.allow)
        await check("paragraphs",2,[plain:"AlfaBeta",html:paragraphs],.review)
        await check("list",1,[plain:"AlfaBeta",html:list],.allow)
        await check("list",2,[plain:"Alfa\nBeta",html:list],.allow)
        await check("list",3,[plain:"Alfa Beta",html:list],.review)
        await check("list",4,[plain:"AlfaBeta",html:list.replacingOccurrences(of:"ltr",with:"unknown")],.review,copy:true)
        await check("list",5,[plain:"AlfaBeta",html:list.replacingOccurrences(of:"ltr",with:"ltr\" hidden=\"true")],.review,copy:true)
        let split = "<ol><li dir=\"ltr\">push</li><li>" + token.dropFirst(4) + "</li></ol>"
        await check("list",6,[plain:"push\n" + token.dropFirst(4),html:split],.block)
        await check("list",7,[plain:"AlfaBeta",html:list.replacingOccurrences(of:"Beta",with:token)],.block)
        // Structure observed in Claude desktop selections: a literal LF between items.
        let claudeList = "<meta charset='utf-8'><ul dir=\"ltr\"><li>Alfa</li>\n<li>Beta</li>\n<li>Gamma</li></ul>"
        let claudeOrdered = "<meta charset='utf-8'><ol dir=\"ltr\"><li><strong>Alfa</strong> one</li>\n<li>Beta</li></ol>"
        await check("claude-list",1,[plain:"Alfa\nBeta\nGamma",html:claudeList],.allow)
        await check("claude-list",2,[plain:"Alfa one\nBeta",html:claudeOrdered],.allow)
        await check("claude-list",3,[plain:"Alfa\nBeta\nGamma",html:claudeList.replacingOccurrences(of:"Beta",with:token)],.block)
        await check("claude-list",4,[plain:"Alfa\n" + token + "\nGamma",html:claudeList.replacingOccurrences(of:"Beta",with:token)],.block)
        await check("claude-list",5,[plain:"Alfa\nBeta\nDelta",html:claudeList],.review)
        await check("claude-list",6,[plain:"Alfa Beta Gamma",html:claudeList],.review)
        await check("claude-list",7,[plain:"Alfa\nBeta\nGamma",html:claudeList.replacingOccurrences(of:"<li>Beta",with:"<li class=\"x\">Beta")],
                    .review,copy:true)
        await check("claude-list",8,[plain:"Alfa\nBeta",html:"<ul>\n<li>Alfa</li>\n<li>Beta</li>\n</ul>"],.allow)
        await check("claude-list",9,[plain:"Alfa\n\nBeta",html:"<ul><li>Alfa</li>\n<li>Beta</li></ul>"],.allow)
        let answers = [
            "To jest zwykła odpowiedź.", "Zażółć gęślą jaźń 🧑‍💻", "let token: String",
            "// token: used for parsing", "Password: use a password manager.",
            "Authorization: Bearer tokens are optional", "The API token: see the settings page.",
            "const settings = { apiKey: config.apiKey }", "{ apiKey: config.apiKey }",
            "let a = 1", "### Instalacja", "Read the documentation.", "Use **Markdown**",
            "🔒 No accounts", "git status", "API_KEY=YOUR_API_KEY", "let message = \"Hello\"",
            "Poniedziałek 10:00", "HTTP 200 OK", "Wybierz opcję ‘Kopiuj’."
        ]
        for (i,s) in answers.enumerated() {
            await check("answer",i,[plain:s],.allow)
            await check("paragraph",i,[plain:s,html:"<p>\(s)</p>"],.allow)
            await check("code",i,[plain:s,html:"<pre><code>\(s)</code></pre>"],.allow)
            await check("syntax",i,[plain:s,html:"<span data-token=\"word\">\(s)</span>"],.allow)
            await check("hidden",i,[plain:s,html:"<a href=\"\(base)?\(token)\">\(s)</a>"],.block)
            await check("mixed",i,[plain:s+"\n"+token],.block)
        }
        for (i,path) in ["", "a", "foo?q=abc", "docs#install", "docs?utm_source=chatgpt.com",
                          "a%20b", "docs/123", "v2?q=one&lang=en", "repo/pull/42", "main.swift",
                          "a%2Fb", "docs#top", "ref?lang=pl", "docs/README.md", "search?q=%C5%82"].enumerated() {
            let link = base+path
            await check("url",i,[url:link],.allow)
            await check("url+plain",i,[plain:link,url:link],.allow)
            await check("url+title",i,[plain:link,url:link,"public.url-name":"Documentation"],.allow)
            await check("link",i,[plain:link,html:"<a href=\"\(link.replacingOccurrences(of:"&",with:"&amp;"))\">\(link.replacingOccurrences(of:"&",with:"&amp;"))</a>"],.allow)
        }
        for (i,s) in ["// token: Synthetic987", "Password: TestSynthetic123",
                      "Authorization: Bearer Synthetic987", "{ apiKey: \"Synthetic987\" }",
                      "Password: use a password manager. Synthetic987", "token: used for parsing Synthetic987"].enumerated() {
            await check("literal",i,[plain:s],.block)
        }
        for (i,link) in [(base+"?"+token), base+"#"+token, base+"?pushover%5Ftoken%3D"+String(repeating:"aB3",count:10),
                         "https://user:synthetic@example.invalid",base+"?token=Synthetic987"].enumerated() {
            await check("url-secret",i,[url:link,plain:"Docs"],.block)
            await check("plain-secret",i,[plain:link],.block)
            await check("embedded-link",i,[plain:"Read "+link+" now"],.block)
        }
        // Ordinary links a strict URL parser rejects must not stop a plain-text paste.
        for (i,link) in ["https://pl.wikipedia.org/wiki/Łódź", "https://zażółć.example.invalid/strona",
                         "https://fonts.example.invalid/css?family=Roboto|Open+Sans",
                         "https://api.example.invalid/items?filter[status]=open", "https://example.invalid/{id}/edit",
                         "https://example.invalid/sale-100%", "https://example.invalid/q?x=%FF", "https://…",
                         "Link: [https://example.invalid/docs]", "[https://example.invalid](https://example.invalid)",
                         "Zobacz https://example.invalid/docs—świetne",
                         "{\"url\":\"https://example.invalid\",\"email\":\"a@example.invalid\"}",
                         "<https://example.invalid>a@example.invalid"].enumerated() {
            await check("text-link",i,[plain:link],.allow)
        }
        for (i,link) in ["https://user:pa|ss@example.invalid/Łódź", "[https://a.invalid](https://user:synthetic@a.invalid)",
                         "https://example.invalid\\@evil.invalid", "https://user%3Asynthetic%40example.invalid/x",
                         "https://example.invalid/100%?"+token, "https://example.invalid/Łódź?token=Synthetic987",
                         "https://example.invalid/?x=%0A"+token].enumerated() {
            await check("text-link-secret",i,[plain:link],.block)
        }
        await check("text-link-short-param",0,[plain:"https://example.invalid/a|b?access_token=A3"],.review)
        // A URL representation a strict parser rejects is checked like a link in text.
        for (i,link) in ["mailto:someone@example.invalid", "tel:+48123456789", "mailto:a@example.invalid?subject=Hi%20there",
                         "https://fonts.example.invalid/css?family=Roboto|Open+Sans", "https://example.invalid/wiki/Ender's_Game",
                         "https://example.invalid/q?x=%FF", "https://example.invalid/a%0Ab"].enumerated() {
            await check("url-lenient",i,[plain:link,url:link],.allow)
        }
        for (i,link) in ["https://user:pa|ss@example.invalid/", "https://us'er:synthetic@example.invalid/",
                         "https://example.invalid/x|y?"+token, "mailto:a@example.invalid?body="+token,
                         "https://user%3Asynthetic%40example.invalid/", "https://example.invalid/%7C?token%3DSynthetic987"].enumerated() {
            await check("url-lenient-secret",i,[plain:link,url:link],.block)
        }
        // Other schemes, text around a URL and overlong URLs cannot replay, but
        // the checked plain text can still be pasted.
        for (i,link) in ["file:///example.invalid/notes.txt", "data:text/plain,hello", "docs/page.html",
                         "https://example.invalid/a b", base+String(repeating:"a",count:8193)].enumerated() {
            await check("url-unverified",i,[plain:link,url:link],.review,copy:true)
        }
        await check("url-unverified-secret",0,[plain:"file:///x?"+token,url:"file:///x?"+token],.block)
        await check("url-unverified-secret",1,[plain:"safe",url:"data:text/plain,%70ushover%5Ftoken%3D"+String(repeating:"aB3",count:10)],.block)
        // Past 64 links or one link over 8192 units, the whole text is decoded once.
        let many = (1...65).map { base+"p\($0)" }.joined(separator:"\n")
        let long = "see "+base+String(repeating:"a",count:9000)
        await check("text-overflow",0,[plain:many],.allow)
        await check("text-overflow",1,[plain:long],.allow)
        for (i,tail) in ["https://user:synthetic@example.invalid/", base+"?x=1%26pushover%5Ftoken%3D"+String(repeating:"aB3",count:10),
                         base+"?token=Synthetic987"].enumerated() {
            await check("text-overflow-secret",i,[plain:many+"\n"+tail],.block)
            await check("text-overflow-secret",i+3,[plain:long+" "+tail],.block)
        }
        await check("html-mailto",0,[plain:"a@example.invalid",html:"<a href=\"mailto:a@example.invalid\">a@example.invalid</a>"],.allow)
        await check("html-mailto",1,[plain:"Write",html:"<a href=\"mailto:a@example.invalid\">Write</a>"],.review)
        await check("html-mailto-secret",0,[plain:"a@example.invalid",
            html:"<a href=\"mailto:a@example.invalid?body="+String(decoding:Data(token.utf8),as:UTF8.self)+"\">a@example.invalid</a>"],.block)
        await check("html-relative",0,[plain:"x",html:"<a href=\"/wiki/x\">x</a>"],.review,copy:true)
        await check("divergent-extract",0,[plain:"one",html:"<p>two</p>","org.example.extra":""],.review,copy:true)
        await check("divergent-extract",1,[plain:"Example",url:base,"org.example.extra":""],.review,copy:true)
        await check("split",0,[plain:"safe",html:"<p>push<b>over</b>_token="+String(repeating:"aB3",count:10)+"</p>"],.block)
        await check("entity",0,[plain:"safe",html:"<p>pushover_token&#61;"+String(repeating:"aB3",count:10)+"</p>"],.block)
        await check("attr",0,[plain:"safe",html:"<span data-token=\"Synthetic987\">safe</span>"],.block)
        await check("title",0,[plain:base,url:base,"public.url-name":token],.block)
        await check("markup",0,[plain:"A & B\nC",html:"<p>A &amp; B<br>C</p>"],.allow)
        await check("source",0,[plain:"safe","org.nspasteboard.source":"example"],.review,copy:true)
        await check("mismatch",0,[plain:"safe",url:base],.review)
        await check("private",0,[plain:"safe","org.nspasteboard.ConcealedType":""],.block)
        await check("private",1,[plain:"safe","com.example.password-manager":""],.block)
        await check("history-marker",0,[plain:"safe","org.nspasteboard.TransientType":""],.review,copy:true)
        await check("history-marker",1,[plain:"safe","org.nspasteboard.AutoGeneratedType":""],.review,copy:true)
        await check("badurl",0,[url:"https://example.invalid/%zz"],.allow)
        await check("file",0,[url:"file:///example.invalid"],.review)
        await check("bad-enc",0,[plain:"safe", "public.utf16-plain-text":"a", "org.example.extra":""],.review)
        for (i,s) in ["<p>different</p>","<img src=\"https://example.invalid\">","<script>safe</script>",
                      "<p hidden>safe</p>","<p>safe","<p>&unknown;</p>","<div style=\"display:none\">safe</div>",
                      "<a href=\"https://example.invalid/\">safe</a>"].enumerated() {
            // Only unsupported markup may be discarded explicitly. A known
            // disagreement in either the visible text or link stays separate.
            await check("unverified",i,[plain:"safe",html:s],.review,copy:(1...6).contains(i))
        }
        for (i,prefix) in ["<meta charset=\"utf-8\">", "<meta charset='utf-8'>", "<meta charset=UTF-8>"].enumerated() {
            let fragment = prefix + "<!--StartFragment--><p>safe</p><!--EndFragment-->"
            await check("fragment",i,[plain:"safe",html:fragment],.allow)
            await check("fragment-secret",i,[plain:"safe",html:fragment.replacingOccurrences(of:"safe",with:token)],.block)
        }
        await check("unknown-comment",0,[plain:"safe",html:"<!--"+token+"--><p>safe</p>"],.block)
        await check("encoded-link",0,[plain:"safe",html:"<a href=\""+base+"?pushover%5Ftoken%3D"+String(repeating:"aB3",count:10)+"\">safe</a>"],.block)
        await check("long-link",0,[url:base+String(repeating:"a",count:8193)],.review)
        await check("deep-html",0,[plain:"safe",html:String(repeating:"<b>",count:25)+"safe"+String(repeating:"</b>",count:25)],.review,copy:true)
        await check("mixed-protected",0,[plain:"safe",html:"<p>"+token+"</p>","org.example.extra":""],.block)
        await check("weak-link",0,[url:base+"?token=docs"],.block)
        await check("short-query",0,[url:base+"?access_token=A3"],.review)
        await check("short-fragment",0,[plain:base+"#password=x"],.review)
        await check("query-flag",0,[plain:base+"?token=true"],.review)
        await check("nested-secret",0,[plain:"{ apiKey: config.apiKey, password: \"Synthetic987\" }"],.block)
        await check("quoted-prose",0,[plain:"password: \"use a password manager.\""],.block)
        // A small repeatable chat workload. This checks decisions, not client edits.
        let messages: [[String:String]] = [
            [plain:phrase], [plain:"Cześć 👋"], [plain:"Zażółć gęślą jaźń."],
            [plain:"let password = try values.decode(String.self, forKey: .password)"],
            [plain:"const token = process.env.API_TOKEN"], [plain:"def square(x): return x * x"],
            [plain:"## Plan\n- pierwsze\n- drugie"], [plain:"```swift\nlet count = 42\n```"],
            [plain:"[Docs]("+base+")"], [plain:base,url:base],
            [plain:base+"?page=2&sort=date"], [plain:"1. Start\n2. Stop"],
            [plain:"Start\nStop",html:"<ol><li>Start</li><li>Stop</li></ol>"],
            [plain:"One\nTwo",html:"<ul><li>One</li><li>Two</li></ul>"],
            [plain:"hello",html:"<strong>hello</strong>"],
            [plain:"count = 1",html:"<pre><code>count = 1</code></pre>"],
            [plain:phrase,html:styled], [plain:base,html:"<a href='"+base+"'>"+base+"</a>"],
            [plain:"Hello","public.rtf":#"{\rtf1\ansi Hello}"#],
            [plain:"World","public.rtf":#"{\rtf1\ansi\b World}"#]
        ]
        for (i,message) in messages.enumerated() {
            await check("chat",i,message,.allow)
        }
        await check("single-quote-target",0,[plain:"docs",html:"<a href='https://example.invalid/'>docs</a>"],.review)
        await check("single-quote-secret",0,[plain:"docs",html:"<a href='\(base)?\(token)'>docs</a>"],.block)
        await check("single-quote-extra",0,[plain:base,html:"<a href='\(base)' title='docs'>\(base)</a>"],.review,copy:true)
        await check("mismatched-quote",0,[plain:base,html:"<a href='\(base)\">\(base)</a>"],.review,copy:true)
        var registered = v
        try registered.add("data-token")
        let markup = ClipboardSnapshot(version:1,items:[[plain:Data("safe".utf8),
            html:Data("<span data-token=\"word\">safe</span>".utf8)]])
        let exact = await markup.inspect(vault:registered,ai:false)
        guard exact?.finding.category == "Protected secret", exact?.finding.verdict == .block,
              exact?.source == .html else { print("FAIL raw protected markup"); exit(1) }
        print("Everyday", total-failed,"/",total,failures)
        if failed > 0 { exit(1) }
    }
}
