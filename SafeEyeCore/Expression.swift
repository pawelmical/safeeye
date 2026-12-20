import Foundation

/// A bounded reader for the right-hand side of an assignment in source code,
/// such as `try container.decode(String.self, forKey: .password)` or
/// `request.form['password']`. It accepts only shapes it knows and reports what
/// it saw. Anything else is nil, which leaves the stricter classification in place.
struct CodeExpression {
    /// Identifiers, member names and Ruby symbols, in order.
    private(set) var names: [String] = []
    /// Contents of string literals, including those inside interpolation.
    private(set) var strings: [String] = []
    private(set) var numbers: [String] = []
    private(set) var calls = 0
    /// A call on the result of a member access or another call: `a.b(x)`, `f().g()`.
    private(set) var methodCalls = 0
    /// `try`, `await`, `new`, `lambda`, `not`.
    private(set) var keyword = false
    /// `??`, `||`, `&&`, `or`, `and`, `==`, `!=` or a ternary.
    private(set) var operators = false
    private(set) var subscripts = 0
    /// Object, array or dictionary literal.
    private(set) var collections = false
    /// Shell command substitution `$(…)`.
    private(set) var substitution = false
    /// Python `...` placeholder argument.
    private(set) var ellipsis = false
    /// Labelled or keyword arguments: `max_length=128`, `forKey: .password`.
    private(set) var labels = 0

    /// True when the whole value is one bare identifier, string or number.
    var isAtom: Bool {
        names.count + strings.count + numbers.count == 1 && calls == 0 && subscripts == 0
            && !keyword && !operators && !collections && !substitution && !ellipsis
    }

    static func parse(_ text: String) -> CodeExpression? {
        let units = Array(text.utf16)
        guard !units.isEmpty, units.count <= Assignment.limit else { return nil }
        var parser = Parser(u: units)
        guard parser.expression(), parser.atEnd() else { return nil }
        return parser.result
    }

    // MARK: Parser

    private struct Parser {
        let u: [UInt16]
        var i = 0
        var depth = 0
        var result = CodeExpression()

        init(u: [UInt16]) { self.u = u }

        func peek(_ offset: Int = 0) -> UInt16 { i + offset < u.count ? u[i + offset] : 0 }

        mutating func blanks() { while i < u.count, u[i] == 32 || u[i] == 9 { i += 1 } }

        mutating func atEnd() -> Bool {
            blanks()
            // A trailing statement terminator or entry separator is not part of the value.
            while i < u.count, u[i] == 59 || u[i] == 44 { i += 1; blanks() }
            return i == u.count
        }

        static func identStart(_ c: UInt16) -> Bool { (65...90).contains(c) || (97...122).contains(c) || c == 95 || c == 36 }
        static func identPart(_ c: UInt16) -> Bool { identStart(c) || (48...57).contains(c) }

        mutating func eat(_ text: String) -> Bool {
            let t = Array(text.utf16)
            guard i + t.count <= u.count, Array(u[i..<i + t.count]) == t else { return false }
            // Words must not run into a following identifier character.
            if let last = t.last, Self.identPart(last), Self.identPart(peek(t.count)) { return false }
            i += t.count
            return true
        }

        mutating func name() -> String? {
            guard Self.identStart(peek()) else { return nil }
            let start = i
            while i < u.count, Self.identPart(u[i]) { i += 1 }
            return String(utf16CodeUnits: Array(u[start..<i]), count: i - start)
        }

        mutating func expression() -> Bool {
            depth += 1
            defer { depth -= 1 }
            guard depth < 24 else { return false }
            guard unary() else { return false }
            while true {
                blanks()
                if eat("?:") || eat("??") || eat("||") || eat("&&") || eat("==") || eat("!=") || eat("or") || eat("and") {
                    result.operators = true
                    blanks()
                    guard unary() else { return false }
                    continue
                }
                // Ternary: `a ? b : c`. A postfix `?` was consumed already when joined.
                if peek() == 63, peek(1) == 32 {
                    i += 1
                    result.operators = true
                    blanks()
                    guard expression() else { return false }
                    blanks()
                    guard peek() == 58 else { return false }
                    i += 1
                    blanks()
                    return expression()
                }
                return true
            }
        }

        mutating func unary() -> Bool {
            blanks()
            if eat("try?") || eat("try!") || eat("try") || eat("await") || eat("new") || eat("not") {
                result.keyword = true
                return unary()
            }
            if eat("lambda") {
                result.keyword = true
                blanks()
                while let _ = name() { blanks(); if peek() == 44 { i += 1; blanks() } }
                guard peek() == 58 else { return false }
                i += 1
                return unary()
            }
            if peek() == 33, peek(1) != 61 { i += 1; return unary() }
            return postfix()
        }

        mutating func postfix() -> Bool {
            guard primary() else { return false }
            var member = false
            while true {
                switch peek() {
                case 46 where Self.identStart(peek(1)):
                    i += 1
                    guard let n = name() else { return false }
                    result.names.append(n)
                    member = true
                    continue
                case 63 where peek(1) == 46:
                    i += 2
                    guard let n = name() else { return false }
                    result.names.append(n)
                    member = true
                    continue
                case 58 where peek(1) == 58:
                    i += 2
                    guard let n = name() else { return false }
                    result.names.append(n)
                    member = true
                    continue
                case 40:
                    i += 1
                    guard list(close: 41, labels: true) else { return false }
                    result.calls += 1
                    if member { result.methodCalls += 1 }
                    member = true
                    continue
                case 91:
                    i += 1
                    guard list(close: 93, labels: false) else { return false }
                    result.subscripts += 1
                    continue
                case 33 where peek(1) != 61, 63 where peek(1) != 32 && peek(1) != 63 && peek(1) != 0:
                    // Postfix `!` or optional `?` joined to the operand.
                    i += 1
                    continue
                case 63 where peek(1) == 0:
                    i += 1
                    continue
                default:
                    return true
                }
            }
        }

        mutating func primary() -> Bool {
            blanks()
            let c = peek()
            if c == 36, peek(1) == 40 {
                i += 2
                result.substitution = true
                return shell(close: 41)
            }
            if c == 96 { i += 1; result.substitution = true; return shell(close: 96) }
            if c == 34 || c == 39 { return string() }
            if (c == 102 || c == 114 || c == 98 || c == 117), peek(1) == 34 || peek(1) == 39 { i += 1; return string() }
            if c == 46, peek(1) == 46, peek(2) == 46 { i += 3; result.ellipsis = true; return true }
            if c == 46, Self.identStart(peek(1)) {
                i += 1
                guard let n = name() else { return false }
                result.names.append(n)
                return true
            }
            if c == 58, Self.identStart(peek(1)) {
                i += 1
                guard let n = name() else { return false }
                result.names.append(n)
                return true
            }
            if (48...57).contains(c) {
                let start = i
                while i < u.count, Self.identPart(u[i]) || u[i] == 46 { i += 1 }
                result.numbers.append(String(utf16CodeUnits: Array(u[start..<i]), count: i - start))
                return true
            }
            if c == 40 {
                i += 1
                guard expression() else { return false }
                blanks()
                guard peek() == 41 else { return false }
                i += 1
                return true
            }
            if c == 91 { i += 1; result.collections = true; return list(close: 93, labels: false) }
            if c == 123 { i += 1; result.collections = true; return list(close: 125, labels: true) }
            guard let n = name() else { return false }
            result.names.append(n)
            return true
        }

        /// Arguments, subscripts and collection entries: `label: expr`, `name=expr`,
        /// `"key": expr`, `*args`, `**kwargs`, `...`, shorthand names.
        mutating func list(close: UInt16, labels: Bool) -> Bool {
            blanks()
            if peek() == close { i += 1; return true }
            while true {
                blanks()
                while peek() == 42 || peek() == 38 { i += 1 }
                if labels {
                    let mark = i
                    if peek() == 34 || peek() == 39 {
                        // A quoted key followed by `:` is a dictionary entry.
                        let saved = result
                        if string() {
                            blanks()
                            if peek() == 58, peek(1) != 58 { i += 1 } else { i = mark; result = saved }
                        } else { i = mark; result = saved }
                    } else if let label = name() {
                        blanks()
                        if (peek() == 58 && peek(1) != 58) || (peek() == 61 && peek(1) != 61 && peek(1) != 62) {
                            result.names.append(label)
                            result.labels += 1
                            i += 1
                        } else { i = mark }
                    }
                }
                guard expression() else { return false }
                blanks()
                if peek() == 44 { i += 1; blanks(); if peek() == close { i += 1; return true }; continue }
                guard peek() == close else { return false }
                i += 1
                return true
            }
        }

        mutating func string() -> Bool {
            let quote = peek()
            i += 1
            let start = i
            while i < u.count {
                if u[i] == 92 { i += 2; continue }
                if u[i] == quote {
                    result.strings.append(String(utf16CodeUnits: Array(u[start..<i]), count: i - start))
                    i += 1
                    return true
                }
                i += 1
            }
            return false
        }

        /// Shell words inside `$( … )` or backticks. Quoted words count as strings.
        mutating func shell(close: UInt16) -> Bool {
            var word: [UInt16] = []
            func flush(_ r: inout CodeExpression) {
                if !word.isEmpty { r.strings.append(String(utf16CodeUnits: word, count: word.count)) }
                word.removeAll()
            }
            while i < u.count {
                let c = u[i]
                if c == close { flush(&result); i += 1; return true }
                if c == 34 || c == 39 {
                    flush(&result)
                    guard string() else { return false }
                    continue
                }
                if c == 40 || c == 96 { return false }
                if c == 32 || c == 9 || c == 124 { flush(&result) } else { word.append(c) }
                i += 1
            }
            return false
        }
    }
}

extension CodeExpression {
    /// Literal text that names something rather than holds a secret: empty, an
    /// environment or key name, a short tag such as `1h`, or prose. A run of eight
    /// or more letters and digits mixed together, a long number, or random-looking
    /// case changes is not a name.
    static func nameLike(_ text: String) -> Bool {
        guard text.utf16.count <= 128 else { return false }
        if text.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) { return false }
        var stripped = text
        // Interpolated parts are code, not literal text.
        if text.contains(where: { $0 == "{" || $0 == "(" }) {
            for regex in interpolations {
                stripped = regex.stringByReplacingMatches(in: stripped, range: NSRange(location: 0, length: (stripped as NSString).length), withTemplate: " ")
            }
        }
        let runs = stripped.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) })
        for run in runs where !technical(run) {
            let digits = run.filter(\.isNumber).count
            let letters = run.count - digits
            if digits > 0 && letters > 0 && run.count >= 5 { return false }
            if letters == 0 && digits >= 6 { return false }
            if letters >= 10 && digits == 0 && caseChanges(run) * 3 > letters { return false }
        }
        return true
    }

    /// Algorithm, encoding and version names that mix letters and digits.
    private static let technicalName = try! NSRegularExpression(pattern:
        #"^(?i:sha\d{1,3}|md5|base\d{2}|utf\d{1,2}|oauth\d|https?\d|ipv\d|x\d{3}|pkcs\d{1,2}|ed\d{3,5}|aes\d{3}|[hrep]s\d{3}|v\d{1,3}|ec2|s3|k8s|i18n|l10n)$"#)

    private static func technical(_ run: Substring) -> Bool {
        let text = String(run)
        return technicalName.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// An identifier in source code that looks generated rather than named:
    /// letters and digits alternating more than once, four or more digits next to
    /// four or more letters, or random-looking case changes.
    static func generatedName(_ text: String) -> Bool {
        // `oauth2_scheme`, `client_v2_key`: judge each underscore part on its own.
        let parts = text.split(separator: "_")
        if parts.count > 1 { return parts.contains { generatedName(String($0)) } }
        var transitions = 0, digits = 0, letters = 0
        var previousDigit: Bool?
        for c in text where c.isASCII && (c.isLetter || c.isNumber) {
            let digit = c.isNumber
            if digit { digits += 1 } else { letters += 1 }
            if let previousDigit, previousDigit != digit { transitions += 1 }
            previousDigit = digit
        }
        if transitions >= 2 || (digits >= 4 && letters >= 4) { return true }
        return letters >= 10 && caseChanges(Substring(text)) * 3 > letters
    }

    private static func caseChanges(_ run: Substring) -> Int {
        var changes = 0
        var previous: Bool?
        for c in run where c.isLetter {
            let upper = c.isUppercase
            if let previous, previous != upper { changes += 1 }
            previous = upper
        }
        return changes
    }

    /// Whether a name or literal inside the value ends with the key, as in
    /// `get_password`, `.password`, `'password'` or `"OpenAI:ApiKey"`.
    func mirrors(_ key: String) -> Bool {
        let wanted = Self.normal(key)
        guard !wanted.isEmpty else { return false }
        let symbol = Self.symbol
        for name in names {
            let range = NSRange(location: 0, length: (name as NSString).length)
            if symbol.firstMatch(in: name, range: range) != nil, Self.normal(name).hasSuffix(wanted) { return true }
        }
        return strings.contains { Self.nameLike($0) && Self.normal($0).hasSuffix(wanted) }
    }

    private static let symbol = try! NSRegularExpression(pattern: #"^(?:[a-z][A-Za-z0-9]*|[a-z_][a-z0-9_]*|[A-Z][A-Z0-9_]*)$"#)
    private static let interpolations = [#"\\\([^()]*\)"#, #"[$#]\{[^{}]*\}"#, #"\{[A-Za-z_][A-Za-z0-9_.]*\}"#].map { try! NSRegularExpression(pattern: $0) }

    static func normal(_ text: String) -> String { text.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }
}
