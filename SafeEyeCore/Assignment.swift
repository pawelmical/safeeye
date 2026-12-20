import Foundation

/// How much a matched credential value can be trusted to be harmless.
enum ValueClass: Sendable, Equatable {
    /// Cannot be a credential literal: an explicit placeholder, null, an
    /// environment lookup, or a reference with local source-code evidence.
    case harmless
    /// Could be code or configuration. Never allowed automatically; scanned as REVIEW.
    case ambiguous
    /// Treated as a credential literal. Scanned as BLOCK.
    case literal
}

/// Classifies the value of a `key = value` or `key: value` match.
/// Anything not positively recognised is a literal. Inputs are bounded:
/// at most `limit` UTF-16 units of value and 256 units of line context.
enum Assignment {
    static let limit = 512

    private static func compile(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }
    private static func full(_ regex: NSRegularExpression, _ value: String) -> Bool {
        regex.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) != nil
    }
    private static func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: Grammars (anchored)

    // Placeholder vocabulary: what a documentation placeholder names.
    private static let noun = #"(?:api[_ -]?key|api[_ -]?token|access[_ -]?token|auth[_ -]?token|bearer[_ -]?token|client[_ -]?secret|secret[_ -]?key|private[_ -]?key|token|password|passwd|secret|key|credentials?|pat)"#
    /// Explicit documentation placeholders.
    private static let placeholder = compile(
        #"^(?:"# +
        #"<(?i:(?:your[_ -])?(?:[a-z]+[_ -])?"# + noun + #")>"# +                 // <YOUR_PASSWORD>, <token>, <github-token>
        #"|(?i:your_(?:[a-z]+_)?"# + noun.replacingOccurrences(of: "[_ -]", with: "_") + #"(?:_here)?)"# +  // YOUR_API_KEY, your_stripe_api_key
        #"|(?i:your-(?:[a-z]+-)?"# + noun.replacingOccurrences(of: "[_ -]", with: "-") + #"(?:-here)?)"# +  // your-api-key-here
        #"|REPLACE_ME|REPLACE_WITH_[A-Z_]{1,48}"# +
        #"|x{3,16}|X{3,16}|\*{3,16}|\.{3}"# +
        #"|example|placeholder|redacted|\[REDACTED\]|<REDACTED>"# +
        #")$"#)
    /// Template engines: {{ name }}, {{ .Values.x }}, ${{ secrets.X }}. No digits.
    private static let template = compile(#"^\$?\{\{\s*\.?[A-Za-z_][A-Za-z_.]*\s*\}\}$"#)
    /// Shell-style variables: ${NAME} or $NAME (uppercase, no digits).
    private static let variable = compile(#"^(?:\$\{[A-Za-z_][A-Za-z0-9_]*\}|\$[A-Z][A-Z_]*)$"#)
    /// Change-me markers that are also common default passwords.
    /// `${NAME:?message}` fails when unset; `${NAME:-default}` falls back to a literal default.
    private static let checkedVariable = compile(#"^\$\{[A-Za-z_][A-Za-z0-9_]*:?\?[^{}]*\}$"#)
    private static let defaultedVariable = compile(#"^\$\{[A-Za-z_][A-Za-z0-9_]*:?[-=]([^{}]*)\}$"#)
    /// A value that is entirely one interpolated expression: `\(token)`, `#{token}`, f-string `{token}`.
    private static let interpolation = compile(#"^(?:\\\([A-Za-z_][A-Za-z0-9_.]*\)|#\{[A-Za-z_@][A-Za-z0-9_.]*\}|\{[a-z_][A-Za-z0-9_.]*\}|%\([A-Za-z_][A-Za-z0-9_]*\)s)$"#)
    private static let weakDefault = compile(#"^(?i:change[_-]?me|replace[_-]?me|changeit)$"#)
    private static let nullish = compile(#"^(?:nil|null|NULL|Null|None|undefined|nullptr|true|false|True|False)$"#)
    private static let typeName = compile(#"^(?:(?:str|bytes)\s*\|\s*None|String|Substring|Data|SecureString|SecretString|SecretStr|NSString|string|str|bytes|Bytes|char\[\]|CharArray|&(?:'static\s+)?str|Option<(?:String|&str)>|Optional\[(?:str|bytes|SecretStr)\]|Optional<String>|[A-Z][A-Za-z0-9_]*<[^<>]*(?:<[^<>]*>[^<>]*)*>)[?!]?"#)
    private static let envName = #"(?:"[A-Z][A-Z0-9_]*"|'[A-Z][A-Z0-9_]*')"#
    private static let environment = compile(#"^(?:await\s+)?(?:process\.env\.[A-Za-z_][A-Za-z0-9_]*|process\.env\["# + envName + #"\]|import\.meta\.env\.[A-Za-z_][A-Za-z0-9_]*|(?:os\.)?(?:getenv|Getenv)\("# + envName + #"\)|os\.environ(?:\.get\("# + envName + #"\)|\["# + envName + #"\])|ENV(?:\.fetch\("# + envName + #"\)|\["# + envName + #"\])|\$_ENV\["# + envName + #"\]|System\.getenv\("# + envName + #"\)|Environment\.GetEnvironmentVariable\("# + envName + #"\)|(?:std::)?env::var\("# + envName + #"\)(?:\?|\.ok\(\)|\.unwrap\(\))*|Deno\.env\.get\("# + envName + #"\)|ProcessInfo\.processInfo\.environment\["# + envName + #"\])(?:!|\s*(?:\?\?|\|\|)\s*(?:""|''|nil|null|undefined))?$"#)
    /// Identifier chains, `::` paths and calls whose arguments are identifiers only.
    private static let reference = compile(#"^(?:(?:await|try[?!]?|new)\s+)*[A-Za-z_$][A-Za-z0-9_$]*(?:[?!]?\.[A-Za-z_$][A-Za-z0-9_$]*|::[A-Za-z_][A-Za-z0-9_]*|\((?:\s*(?:[A-Za-z_][A-Za-z0-9_]*\s*:\s*)?[A-Za-z_$][A-Za-z0-9_$.]*\s*(?:,\s*(?:[A-Za-z_][A-Za-z0-9_]*\s*:\s*)?[A-Za-z_$][A-Za-z0-9_$.]*\s*)*)?\))*[?!]?$"#)
    /// A declaration that starts the statement and ends right before the key.
    /// Attributes such as `@State` and Swift `guard let` / `if let` may precede it.
    private static let declaration = compile(#"^\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^()]*\))?\s+)*(?:(?:guard|if|while)\s+)?(?:(?:export|public|private|protected|internal|fileprivate|open|static|final|readonly|override|lazy|weak|pub)\s+)*(?:let(?:\s+mut)?|var|const|val|auto|String|string|SecureString|char\[\]|case)\s+$"#)
    /// A type body or a destructuring declaration on the line: `type Session = {`,
    /// `interface Session {`, `const { DB_PASSWORD: password } =`.
    private static let typeLine = compile(#"^\s*(?:export\s+)?(?:declare\s+)?(?:type|interface|struct|class|data\s+class|record|enum)\s+[A-Z]|^\s*(?:export\s+)?(?:const|let|var)\s*[{\[]"#)
    private static let enumLine = compile(#"^\s*(?:export\s+)?(?:const\s+)?enum\s+[A-Z]"#)
    private static let sqlLine = compile(#"(?i)^\s*(?:update\s+\S+\s+set|insert\s+into|select|alter\s+(?:user|role)|create\s+(?:user|role))\b"#)
    private static let elementLine = compile(#"<[A-Za-z][A-Za-z0-9.]*\s"#)
    /// Terraform references: `var.db_password`, `data.x.y.secret_string`.
    private static let terraform = compile(#"^(?:var|local|data|module|each|path)(?:\.[a-z_][a-z0-9_-]*(?:\[[0-9]+\])?){1,8}$"#)
    /// A Swift condition binding, whose value ends at `,`, `{` or `else`.
    private static let condition = compile(#"^\s*(?:guard|if|while)\s+(?:let|var)\s+$"#)
    /// `self.`, `this.` or `cls.` right before the key, a Ruby `@` or a PHP `$` variable.
    private static let member = compile(#"(?:(?:^|[^A-Za-z0-9_.$])(?:self|this|cls)\._?|(?:^|[\s;{(])[@$])$"#)
    /// A symbol whose name mirrors the key: lowerCamel or UPPER_SNAKE.
    private static let symbol = compile(#"^(?:[a-z][A-Za-z0-9]*|[A-Z][A-Z0-9_]*)$"#)
    private static let symbolOrName = compile(#"^[a-z][a-z0-9_]*$|^[a-z][A-Za-z0-9]*$"#)
    private static let scheme = compile(#"^(?i:bearer|basic|token|digest)(?:\s+(.*))?$"#)
    private static let shortWord = compile(#"^(?:[a-z]{1,15}|[A-Z][a-z]{1,14})$"#)
    private static let proseTerms: Set<String> = ["authentication", "authorization", "auth", "token", "tokens",
        "scheme", "schemes", "header", "headers", "credential", "credentials", "format", "prefix", "type", "string"]
    // Narrow documentation grammar. A sentence-shaped suffix alone cannot
    // excuse an arbitrary first word, quoted literal, shell value or URL.
    private static let instructions = compile(
        #"(?i)^(?:use (?:a |the |your )?(?:password manager|settings page|environment variable)|(?:see|check|open) (?:the |your )?(?:settings(?: page)?|documentation|docs)|used (?:for (?:parsing|testing|authentication|authorization)|to (?:parse|authenticate|authorize))|bearer tokens (?:are|can be) (?:optional|required|used for authentication))[.!]?$"#)

    // MARK: Local syntax evidence

    private struct Site {
        let key: String
        let colon: Bool
        let spaced: Bool
        /// Declaration keyword, `self.`-style member target or an open parenthesis on the line.
        var code: Bool
        let declaredOrMember: Bool
        /// A quoted key or an open `{` / `[`: JSON, YAML flow or object literal, where `,` separates entries.
        let structured: Bool
        /// The key sits inside a string that closes with this quote, e.g. `-H "Authorization: …"`.
        let enclosing: unichar
        /// Unclosed `(` and `[`/`{` before the key. Only these make a closer a boundary.
        let openParens: Bool
        let openBrackets: Bool
        /// The innermost unclosed `(` follows a callee: `login(`, `create!(`. A labelled
        /// or keyword argument, not a parenthesised remark.
        var call = false
        /// `guard let` / `if let` / `while let`.
        var condition = false
        /// `case name = "raw"` in an enum.
        var enumCase = false
        /// The key sits in a `<Tag …` element: `password={password}`.
        var element = false
        /// An `enum` body on the line.
        var enumLine = false
    }

    private static func isBlank(_ c: unichar) -> Bool { c == 32 || c == 9 }

    private static func site(_ s: NSString, key: NSRange, separator: NSRange) -> Site {
        var lineStart = key.location
        while lineStart > 0, lineStart > key.location - 256 {
            let c = s.character(at: lineStart - 1)
            if c == 10 || c == 13 { break }
            lineStart -= 1
        }
        // One backward-free pass over at most 256 UTF-16 units before the key.
        var parens = 0, braces = 0, doubles = 0, singles = 0, statementStart = lineStart
        var openers: [Int] = []
        for index in lineStart..<key.location {
            switch s.character(at: index) {
            case 40: parens += 1; openers.append(index)
            case 41: parens -= 1; if !openers.isEmpty { openers.removeLast() }
            case 91: braces += 1; case 93: braces -= 1
            case 123: braces += 1; statementStart = index + 1
            case 125: braces -= 1; statementStart = index + 1
            case 59: statementStart = index + 1
            case 34: doubles += 1; case 39: singles += 1
            default: break
            }
        }
        // The statement is the part of the line after the last `;`, `{` or `}`.
        let statement = s.substring(with: NSRange(location: statementStart, length: key.location - statementStart))
        let declared = full(declaration, statement) || full(member, statement)
        // An odd quote count means the key is inside a string, unless the key itself is quoted.
        let next = key.location + key.length < s.length ? s.character(at: key.location + key.length) : 0
        let enclosing: unichar = doubles % 2 == 1 && next != 34 ? 34 : singles % 2 == 1 && next != 39 ? 39 : 0
        let spaced = isBlank(s.character(at: max(0, separator.location - 1)))
            || (separator.location + 1 < s.length && isBlank(s.character(at: separator.location + 1)))
        var result = Site(key: s.substring(with: key), colon: s.character(at: separator.location) == 58, spaced: spaced,
                          code: declared || parens > 0, declaredOrMember: declared,
                          structured: braces > 0 || next == 34 || next == 39, enclosing: enclosing,
                          openParens: parens > 0, openBrackets: braces > 0)
        if parens > 0, let open = openers.last, open > lineStart, enclosing == 0 {
            let callee = s.character(at: open - 1)
            result.call = isIdentifier(callee) || [33, 62, 63, 93].contains(callee)
        }
        result.condition = full(condition, statement)
        let line = s.substring(with: NSRange(location: lineStart, length: key.location - lineStart))
        if typeLine.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil {
            result.code = true
            result.call = true
        }
        let lineRange = NSRange(location: 0, length: (line as NSString).length)
        result.enumLine = enumLine.firstMatch(in: line, range: lineRange) != nil
        // SQL: `UPDATE t SET password = crypt($1, …) WHERE …`. A literal there is quoted.
        if enclosing == 0, sqlLine.firstMatch(in: line, range: lineRange) != nil { result.call = true }
        result.element = elementLine.firstMatch(in: line, range: lineRange) != nil
        result.enumCase = trimmed(statement) == "case"
        return result
    }

    // MARK: Value extent

    private enum End { case line, closer, separator, comment, enclosing, uncertain }

    /// What follows a closing quote.
    private enum Follow { case boundary, joined, uncertain }

    private static func restBlank(_ s: NSString, from: Int) -> Bool {
        var j = from
        while j < s.length { let c = s.character(at: j); if c == 10 || c == 13 { return true }; if !isBlank(c) { return false }; j += 1 }
        return true
    }

    /// After a closing quote. A comma directly after the quote is part of a shell
    /// word (`"$X",Secret` is one value), so it separates only with context: code
    /// evidence or structure, and a new entry after it, or nothing after it.
    /// A spaced comma without that context is uncertain. Text joined to the comma is not a boundary.
    private static func afterQuote(_ s: NSString, at index: Int, _ site: Site) -> Follow {
        guard index < s.length, s.character(at: index) == 44 else {
            return boundary(s, at: index, afterQuote: true) ? .boundary : .joined
        }
        if restBlank(s, from: index + 1) { return .boundary }
        if (site.code || site.structured) && startsEntry(s, at: index + 1) { return .boundary }
        return index + 1 < s.length && isBlank(s.character(at: index + 1)) ? .uncertain : .joined
    }

    /// True at the end of input or line, at whitespace, or at punctuation that cannot
    /// continue a credential: `,` `;` `)` `]` `}` `.`. Text joined directly to a
    /// terminator, as in `nil)Secret` or `"$X"Secret`, is not a boundary.
    private static func boundary(_ s: NSString, at index: Int, afterQuote: Bool = false) -> Bool {
        // Further closers (`))`, `"]`) are part of the same boundary: look past them.
        var index = index
        while index < s.length, [41, 93, 125].contains(s.character(at: index)) { index += 1 }
        guard index < s.length else { return true }
        let c = s.character(at: index)
        // After a quote, `.` is not a boundary: shells concatenate `"$X".suffix`.
        // `):` ends a Python signature; `{` opens a body after `) {`.
        if c == 58 || c == 123, !afterQuote, restBlank(s, from: index + 1) { return true }
        return [9, 10, 13, 32, 44, 59].contains(c) || (!afterQuote && c == 46)
    }

    private static func isIdentifier(_ c: unichar) -> Bool {
        (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || c == 95
    }

    /// After `;` or `,`: optional spaces, then a quote, the end of the line, or the next
    /// entry such as `name=`, `name:`, `obj.name =` or `let retries =` (up to four words).
    /// Spaces alone are not enough. Bounded to 128 characters, no regex.
    private static func startsEntry(_ s: NSString, at index: Int) -> Bool {
        let limit = min(s.length, index + 128)
        var i = index
        while i < limit, isBlank(s.character(at: i)) { i += 1 }
        guard i < s.length else { return true }
        // A quote, end of line, or a closer after a trailing comma: `{ password: null, }`.
        if [10, 13, 34, 39, 41, 93, 125].contains(s.character(at: i)) { return true }
        for _ in 0..<4 {
            guard i < limit, isIdentifier(s.character(at: i)), !(48...57).contains(s.character(at: i)) else { return false }
            while i < limit, isIdentifier(s.character(at: i)) || s.character(at: i) == 46 { i += 1 }
            while i < limit, isBlank(s.character(at: i)) { i += 1 }
            if i < limit, [58, 61].contains(s.character(at: i)) { return true }
        }
        return false
    }

    /// Reads an unquoted value. Trailing text is discarded only after a positive
    /// syntactic boundary: a closer whose opener precedes the key, the enclosing
    /// string's quote, `;` / `,` (with code evidence or structure) followed by a new
    /// entry, a `//` comment in code or a ` #` comment. Otherwise the text stays in
    /// the value, so `password=nil)Secret` and `password=nil;Secret` are one literal.
    private static func unquoted(_ s: NSString, from start: Int, _ site: Site) -> (String, End)? {
        let limit = min(s.length, start + Self.limit)
        var depth = 0, quote: unichar = 0, i = start
        var end = End.line
        scan: while i < limit {
            let c = s.character(at: i)
            if quote != 0 {
                if c == 92 { i += 2; continue }
                if c == quote { quote = 0 } else if c == 10 || c == 13 { break scan }
                i += 1
                continue
            }
            switch c {
            case 10, 13: break scan
            case _ where site.enclosing != 0 && c == site.enclosing && depth == 0:
                switch afterQuote(s, at: i + 1, site) {
                case .boundary: end = .enclosing; break scan
                case .uncertain: end = .uncertain; break scan
                case .joined: i += 1; continue
                }
            case 34, 39, 96: quote = c
            case 40, 91, 123: depth += 1
            case 41, 93, 125:
                if depth > 0 { depth -= 1; break }
                let opened = c == 41 ? site.openParens : site.openBrackets
                if opened && boundary(s, at: i + 1) { end = .closer; break scan }
            case 44 where depth == 0 && site.condition:
                end = .separator; break scan
            case 123 where depth == 0 && site.condition && i > start && isBlank(s.character(at: i - 1)):
                end = .separator; break scan
            case 101 where depth == 0 && site.condition && i > start && isBlank(s.character(at: i - 1))
                && i + 4 <= s.length && s.substring(with: NSRange(location: i, length: 4)) == "else"
                && (i + 4 == s.length || [32, 9, 123].contains(s.character(at: i + 4))):
                end = .separator; break scan
            case 59, 44:
                if depth == 0 && (restBlank(s, from: i + 1)
                    || ((site.code || (c == 44 && site.structured)) && startsEntry(s, at: i + 1))) { end = .separator; break scan }
            case 47:
                if depth == 0 && site.code && i + 1 < s.length && s.character(at: i + 1) == 47 { end = .comment; break scan }
            case 35:
                if depth == 0 && i > start && isBlank(s.character(at: i - 1)) { end = .comment; break scan }
            default: break
            }
            i += 1
        }
        if i >= limit && limit < s.length { return nil }
        return (trimmed(s.substring(with: NSRange(location: start, length: min(i, s.length) - start))), end)
    }

    /// Reads a quoted value up to its closing quote on the same line.
    private static func quoted(_ s: NSString, from start: Int, _ site: Site) -> (String, Follow, Int)? {
        let quote = s.character(at: start)
        var i = start + 1
        while i < min(s.length, start + Self.limit) {
            let c = s.character(at: i)
            if c == 92 { i += 2; continue }
            if c == 10 || c == 13 { return nil }
            if c == quote {
                // Text joined to the closing quote belongs to the same value.
                let follow = afterQuote(s, at: i + 1, site)
                guard follow != .joined else { return nil }
                return (s.substring(with: NSRange(location: start + 1, length: i - start - 1)), follow, i + 1)
            }
            i += 1
        }
        return nil
    }

    // MARK: Classification

    /// `match` must provide named groups `key`, `sep` and `q` (the optional opening quote).
    static func classify(_ match: NSTextCheckingResult, in s: NSString) -> ValueClass {
        let site = site(s, key: match.range(withName: "key"), separator: match.range(withName: "sep"))
        let start = match.range(withName: "q").location
        let sep = match.range(withName: "sep")
        let gap = s.substring(with: NSRange(location: sep.location + 1, length: start - sep.location - 1))
        if gap.contains(where: { $0 == "\n" || $0 == "\r" }) {
            // `password:` with the value on a later line. A child mapping key there
            // (`secretKeyRef:`) is structure, not the value. Anything else is the value.
            var end = start
            while end < s.length, !isBlank(s.character(at: end)), ![10, 13].contains(s.character(at: end)) { end += 1 }
            let word = s.substring(with: NSRange(location: start, length: end - start))
            if word.count > 1, word.hasSuffix(":"), word.dropLast().allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) {
                return .harmless
            }
        }
        if s.character(at: start) == 34 || s.character(at: start) == 36,
           let known = quotedSubstitution(s, from: start, site) { return known }
        if site.element, s.character(at: start) == 123, let known = elementExpression(s, from: start) { return known }
        if [34, 39, 96].contains(s.character(at: start)) {
            guard let (content, follow, after) = quoted(s, from: start, site) else { return .literal }
            // `case token = "access_token"`: an enum raw value naming its own key.
            if site.enumCase || site.enumLine, full(symbolOrName, content), CodeExpression.normal(content).hasSuffix(CodeExpression.normal(site.key)) {
                return .harmless
            }
            var result = quotedContent(content, quote: s.character(at: start), key: site.key)
            // `"Bearer " + token`: a bare scheme joined to a variable.
            if result == .literal, site.key.lowercased() == "authorization", case .some(let rest) = afterScheme(content),
               rest?.isEmpty ?? true, concatenatesVariable(s, from: after) {
                result = .harmless
            }
            return follow == .uncertain ? atLeastAmbiguous(result) : result
        }
        guard let (value, end) = unquoted(s, from: start, site), !value.isEmpty else { return .literal }
        // A spaced comma after an enclosing quote without context: classify, then raise to REVIEW.
        if end == .uncertain { return atLeastAmbiguous(unquotedValue(value, end: .enclosing, site)) }
        return unquotedValue(value, end: end, site)
    }

    /// After a closing quote: `+ token`, `. $token` or `.. token`, with no further quote on the line.
    private static func concatenatesVariable(_ s: NSString, from index: Int) -> Bool {
        var end = index
        while end < s.length, ![10, 13].contains(s.character(at: end)) { end += 1 }
        let tail = s.substring(with: NSRange(location: index, length: end - index))
        return tail.range(of: #"^\s*(?:\+|\.\.?)\s*\$?[A-Za-z_][A-Za-z0-9_.?!]*(?:\(\))?\s*[,;)}\]]*\s*$"#, options: .regularExpression) != nil
    }

    /// `"$(cat "$HOME/.config/app/token")"`: command substitution inside double
    /// quotes, which may itself contain quotes. nil when the value is not one.
    private static func quotedSubstitution(_ s: NSString, from start: Int, _ site: Site) -> ValueClass? {
        let bare = s.character(at: start) == 36
        let open = bare ? start : start + 1
        guard open + 1 < s.length, s.character(at: open) == 36, s.character(at: open + 1) == 40 else { return nil }
        var i = open + 2, depth = 1, quote: unichar = 0
        while i < min(s.length, start + Self.limit), depth > 0 {
            let c = s.character(at: i)
            if c == 10 || c == 13 { return nil }
            if quote != 0 { if c == 92 { i += 2; continue }; if c == quote { quote = 0 } }
            else if c == 34 || c == 39 { quote = c }
            else if c == 40 { depth += 1 } else if c == 41 { depth -= 1 }
            i += 1
        }
        if bare {
            // Unquoted: the shell word ends at a blank, the line end or `;`.
            guard depth == 0, i == s.length || [9, 32, 10, 13, 59].contains(s.character(at: i)) else { return nil }
        } else {
            guard depth == 0, i < s.length, s.character(at: i) == 34, afterQuote(s, at: i + 1, site) == .boundary else { return nil }
        }
        guard let e = CodeExpression.parse(s.substring(with: NSRange(location: open, length: (bare ? i : i) - open))) else { return nil }
        return e.strings.allSatisfy({ placeholderClass($0, quote: 0) == .harmless || CodeExpression.nameLike($0) }) ? .harmless : .literal
    }

    /// A JSX attribute `password={password}`: the braces hold a code expression.
    private static func elementExpression(_ s: NSString, from start: Int) -> ValueClass? {
        var i = start + 1, depth = 1
        while i < min(s.length, start + Self.limit), depth > 0 {
            let c = s.character(at: i)
            if c == 10 || c == 13 { return nil }
            if c == 123 { depth += 1 } else if c == 125 { depth -= 1 }
            i += 1
        }
        guard depth == 0, i == s.length || [9, 32, 47, 62, 10, 13].contains(s.character(at: i)),
              let e = CodeExpression.parse(s.substring(with: NSRange(location: start + 1, length: i - start - 2))) else { return nil }
        guard e.strings.allSatisfy({ placeholderClass($0, quote: 0) == .harmless || CodeExpression.nameLike($0) }) else { return .literal }
        // A lone string in braces is still a literal value.
        return e.isAtom && !e.strings.isEmpty ? nil : .harmless
    }

    private static func atLeastAmbiguous(_ value: ValueClass) -> ValueClass {
        value == .harmless ? .ambiguous : value
    }

    private static func quotedContent(_ content: String, quote: unichar, key: String) -> ValueClass {
        // An empty string is a default, not a credential.
        if content.isEmpty { return .harmless }
        var content = content
        if key.lowercased() == "authorization", let rest = afterScheme(content) {
            guard let rest else { return .harmless }
            content = rest
        }
        return placeholderClass(content, quote: quote) ?? .literal
    }

    /// nil when the value is not placeholder-shaped at all.
    private static func placeholderClass(_ value: String, quote: unichar) -> ValueClass? {
        if full(placeholder, value) || full(template, value) || full(checkedVariable, value) { return .harmless }
        if let match = defaultedVariable.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) {
            // The default is a literal: judge it like any other value.
            let fallback = (value as NSString).substring(with: match.range(at: 1))
            if fallback.isEmpty { return quote == 39 ? .ambiguous : .harmless }
            return placeholderClass(fallback, quote: quote) ?? .literal
        }
        if full(interpolation, value) { return quote == 39 ? .ambiguous : .harmless }
        // Single quotes suppress interpolation in shells and SQL, but not in every format.
        if full(variable, value) { return quote == 39 ? .ambiguous : .harmless }
        if full(weakDefault, value) { return .ambiguous }
        return nil
    }

    /// For Authorization values: `.some(nil)` for a bare scheme, `.some(rest)` after a scheme.
    private static func afterScheme(_ value: String) -> String?? {
        guard let match = scheme.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) else { return nil }
        let token = match.range(at: 1)
        return .some(token.location == NSNotFound ? nil : trimmed((value as NSString).substring(with: token)))
    }

    private static func unquotedValue(_ value: String, end: End, _ site: Site) -> ValueClass {
        if site.colon, site.spaced, !site.structured, site.enclosing == 0,
           end == .line, full(instructions,value) { return .harmless }
        if site.colon, site.openBrackets, site.enclosing == 0,
           value.contains("."), full(reference,value), mirrors(value,site.key) {
            return .harmless
        }
        if site.key.lowercased() == "authorization", let rest = afterScheme(value) {
            guard let rest else { return .harmless }
            if let first = rest.utf16.first, [34, 39, 96].contains(first) { return .literal }
            return placeholderClass(rest, quote: 0) ?? .literal
        }
        if let known = placeholderClass(value, quote: 0) { return known }
        if full(nullish, value) || full(environment, value) { return .harmless }
        if let known = codeValue(value, site) { return known }
        if full(terraform, value) { return .harmless }
        let ns = value as NSString
        if site.colon {
            guard let type = typeName.firstMatch(in: value, range: NSRange(location: 0, length: ns.length)) else { return .literal }
            let typeText = ns.substring(with: type.range)
            let rest = trimmed(ns.substring(from: type.range.length))
            // A structural type, a declaration, a parameter list or a trailing `;` shows code.
            // `password: str = …` is an annotated assignment, itself a code shape. A
            // secret wrapper type (`SecretStr`, `SecureString`) is never itself a password.
            let wrapper = ["SecretStr", "SecretString", "SecureString", "SecretBytes"].contains(typeText)
            let typed = site.code || end == .separator || typeText.contains { "?[]<>|&".contains($0) }
                || (rest.hasPrefix("=") && !rest.hasPrefix("==")) || wrapper
            if rest.isEmpty { return typed ? .harmless : .ambiguous }
            guard rest.hasPrefix("="), !rest.hasPrefix("=="), typed else { return .literal }
            let continuation = trimmed(String(rest.dropFirst()))
            if let first = continuation.utf16.first, [34, 39, 96].contains(first) {
                let inner = continuation.dropFirst()
                guard let last = inner.utf16.last, last == first else { return .literal }
                return quotedContent(String(inner.dropLast()), quote: first, key: site.key)
            }
            var declared = site
            declared = Site(key: site.key, colon: false, spaced: true, code: true, declaredOrMember: true,
                            structured: site.structured, enclosing: site.enclosing,
                            openParens: site.openParens, openBrackets: site.openBrackets)
            declared.call = site.call
            return unquotedValue(continuation, end: end, declared)
        }
        if value.caseInsensitiveCompare(site.key) == .orderedSame { return site.declaredOrMember || site.call ? .harmless : .literal }
        if site.declaredOrMember || site.call, let known = codeTokens(value) { return known }
        guard full(reference, value), value.contains(where: { ".(:".contains($0) }) else { return .literal }
        if site.code || mirrors(value, site.key) { return .harmless }
        // Whitespace alone does not show source code; it only lowers BLOCK to REVIEW.
        return site.spaced ? .ambiguous : .literal
    }

    /// A source expression with evidence that it is code: the statement's syntax
    /// (declaration, member, call argument), a keyword such as `try` or `await`, an
    /// operator, chained method calls, command substitution, or a name or literal
    /// inside it that mirrors the key. Every literal inside must name something;
    /// one that could be a password makes the whole value a literal. nil without
    /// evidence, so the stricter rules below still decide.
    private static func codeValue(_ value: String, _ site: Site) -> ValueClass? {
        guard let e = CodeExpression.parse(value) else { return nil }
        for text in e.strings where placeholderClass(text, quote: 0) != .harmless && !CodeExpression.nameLike(text) {
            return .literal
        }
        if e.numbers.contains(where: { $0.filter(\.isNumber).count >= 6 }) { return .literal }
        if e.isAtom {
            // `f(password=pw)`, `{ DB_PASSWORD: password }`: a plain variable passed by name.
            guard site.call, e.strings.isEmpty, e.numbers.isEmpty, let name = e.names.first,
                  full(symbol, name) || full(symbolOrName, name), !CodeExpression.generatedName(name),
                  // `hunter2` could be a bare password; `oauth2_scheme` is a snake_case name.
                  !name.contains(where: \.isNumber) || name.contains("_") else { return nil }
            return .harmless
        }
        // A lookup by name (`configuration["Stripe:SecretKey"]`) or keyword arguments
        // (`CharField(max_length=128)`) are code shapes configuration values do not take.
        let evidence = site.code || site.call || e.keyword || e.operators || e.substitution || e.ellipsis
            || e.methodCalls >= 2 || e.labels > 0 || (e.subscripts > 0 && !e.strings.isEmpty) || e.mirrors(site.key)
        return evidence ? .harmless : nil
    }

    /// Declared code the expression reader does not cover, such as a Rust `match`.
    /// Harmless only when it has at least two identifiers and nothing that could
    /// be a credential: every string literal names something, no identifier mixes
    /// letters and digits like a generated value, and no long number.
    private static func codeTokens(_ value: String) -> ValueClass? {
        var identifiers = 0
        var i = value.startIndex
        while i < value.endIndex {
            let c = value[i]
            if c == "\"" || c == "'" {
                guard let close = value[value.index(after: i)...].firstIndex(of: c) else { return nil }
                let text = String(value[value.index(after: i)..<close])
                guard placeholderClass(text, quote: 0) == .harmless || CodeExpression.nameLike(text) else { return .literal }
                i = value.index(after: close)
                continue
            }
            if c.isASCII && (c.isLetter || c == "_") {
                var j = i
                while j < value.endIndex, value[j].isASCII, value[j].isLetter || value[j].isNumber || value[j] == "_" { j = value.index(after: j) }
                guard !CodeExpression.generatedName(String(value[i..<j])) else { return .literal }
                identifiers += 1
                i = j
                continue
            }
            if c.isNumber {
                var j = i
                while j < value.endIndex, value[j].isNumber { j = value.index(after: j) }
                if value.distance(from: i, to: j) >= 6 { return .literal }
                i = j
                continue
            }
            // Backticks, backslashes or non-ASCII text are outside this check.
            guard c.isASCII, c != "`", c != "\\" else { return nil }
            i = value.index(after: i)
        }
        return identifiers >= 2 ? .harmless : nil
    }

    /// `settings.DB_PASSWORD`, `config.apiKey`, `getPassword()`: the referenced
    /// symbol's own name ends with the key, which configuration literals rarely do.
    private static func mirrors(_ value: String, _ key: String) -> Bool {
        let callee = value.split(separator: "(", maxSplits: 1).first.map(String.init) ?? value
        guard let last = callee.split(whereSeparator: { ".:?!".contains($0) }).last.map(String.init),
              full(symbol, last) else { return false }
        func normal(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        return normal(last).hasSuffix(normal(key))
    }

    // MARK: Bearer

    /// `Bearer <value>` outside an Authorization assignment.
    static func bearer(_ match: NSTextCheckingResult, in s: NSString) -> ValueClass {
        let value = s.substring(with: match.range(withName: "value"))
        if let known = placeholderClass(value, quote: 0) { return known }
        guard full(shortWord, value) else { return .literal }
        // Only a recognised prose term is harmless. A following word is not evidence.
        if proseTerms.contains(value.lowercased()) { return .harmless }
        return .ambiguous
    }
}
