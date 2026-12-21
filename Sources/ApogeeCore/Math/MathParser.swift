import Foundation

/// A small recursive-descent calculator over Double. Deliberately not NSExpression, which
/// raises Objective-C exceptions Swift cannot catch.
///
/// Supports + - * / ^ and %, brackets, `pi`, `e`, a few functions, thousands separators,
/// and percentages: `20% of 150` is 30, `100 + 10%` is 110, `10 % 3` is the remainder 1.
public enum MathParser {
    public struct Evaluation: Equatable, Sendable {
        public let value: Double
        /// The expression as understood, for the subtitle.
        public let expression: String
    }

    /// Returns nil when the text is not a calculation. A lone number is not one,
    /// so typing "2" does not hijack the list.
    public static func evaluate(_ input: String) -> Evaluation? {
        guard let tokens = Lexer.tokenize(input), !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens)
        guard let result = parser.parseAll(), result.isFinite, parser.sawOperation else { return nil }
        let expression = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return Evaluation(value: result, expression: expression)
    }

    // MARK: Tokens

    enum Token: Equatable {
        case number(Double)
        case ident(String)
        case op(Character)   // + - * / ^ %
        case lparen, rparen
    }

    enum Lexer {
        static func tokenize(_ input: String) -> [Token]? {
            let chars = Array(input.lowercased()
                .replacingOccurrences(of: "×", with: "*")
                .replacingOccurrences(of: "÷", with: "/")
                .replacingOccurrences(of: "−", with: "-"))
            var tokens: [Token] = []
            var i = 0
            while i < chars.count {
                let c = chars[i]
                if c.isWhitespace { i += 1; continue }
                if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                    guard let (value, next) = number(chars, from: i) else { return nil }
                    tokens.append(.number(value))
                    i = next
                } else if c.isLetter {
                    var j = i
                    while j < chars.count, chars[j].isLetter { j += 1 }
                    tokens.append(.ident(String(chars[i..<j])))
                    i = j
                } else if "+-*/^%".contains(c) {
                    tokens.append(.op(c)); i += 1
                } else if c == "(" { tokens.append(.lparen); i += 1 }
                else if c == ")" { tokens.append(.rparen); i += 1 }
                else { return nil }
            }
            return tokens
        }

        /// Digits with optional `1,234,567` grouping and a decimal part.
        private static func number(_ chars: [Character], from start: Int) -> (Double, Int)? {
            var text = ""
            var i = start
            while i < chars.count {
                let c = chars[i]
                if c.isNumber { text.append(c); i += 1 }
                else if c == ",", isGroup(chars, at: i) { i += 1 }
                else { break }
            }
            if i < chars.count, chars[i] == "." {
                text.append("."); i += 1
                while i < chars.count, chars[i].isNumber { text.append(chars[i]); i += 1 }
            }
            guard let value = Double(text) else { return nil }
            return (value, i)
        }

        /// A comma is a thousands separator only when exactly three digits follow.
        private static func isGroup(_ chars: [Character], at i: Int) -> Bool {
            guard i + 3 < chars.count, chars[(i + 1)...(i + 3)].allSatisfy(\.isNumber) else { return false }
            return i + 4 >= chars.count || !chars[i + 4].isNumber
        }
    }

    // MARK: Parser

    struct Parser {
        let tokens: [Token]
        var pos = 0
        var sawOperation = false

        init(tokens: [Token]) { self.tokens = tokens }

        mutating func parseAll() -> Double? {
            guard let (v, _) = expression(), pos == tokens.count else { return nil }
            return v
        }

        private var peek: Token? { pos < tokens.count ? tokens[pos] : nil }
        private func peek(at offset: Int) -> Token? { pos + offset < tokens.count ? tokens[pos + offset] : nil }

        // value plus "this term was a bare percentage" (for `100 + 10%`)
        private mutating func expression() -> (Double, Bool)? {
            guard var (lhs, isPct) = term() else { return nil }
            while case .op(let o)? = peek, o == "+" || o == "-" {
                pos += 1; sawOperation = true
                guard let (rhs, rhsPct) = term() else { return nil }
                let amount = rhsPct ? lhs * rhs : rhs
                lhs = o == "+" ? lhs + amount : lhs - amount
                isPct = false
            }
            return (lhs, isPct)
        }

        private mutating func term() -> (Double, Bool)? {
            guard var (lhs, isPct) = unary() else { return nil }
            while case .op(let o)? = peek, o == "*" || o == "/" || o == "%" {
                pos += 1; sawOperation = true
                guard let (rhs, _) = unary() else { return nil }
                switch o {
                case "*": lhs *= rhs
                case "/": if rhs == 0 { return nil }; lhs /= rhs
                default: if rhs == 0 { return nil }; lhs = lhs.truncatingRemainder(dividingBy: rhs)
                }
                isPct = false
            }
            return (lhs, isPct)
        }

        private mutating func unary() -> (Double, Bool)? {
            if case .op(let o)? = peek, o == "-" || o == "+" {
                pos += 1
                guard let (v, _) = unary() else { return nil }
                return (o == "-" ? -v : v, false)
            }
            return power()
        }

        private mutating func power() -> (Double, Bool)? {
            guard let (base, isPct) = postfix() else { return nil }
            if case .op("^")? = peek {
                pos += 1; sawOperation = true
                guard let (exp, _) = unary() else { return nil }
                return (Foundation.pow(base, exp), false)
            }
            return (base, isPct)
        }

        /// Handles `15%` (÷100) and `20% of 150`. A `%` followed by an operand is modulo,
        /// which `term()` handles, so it is left alone here.
        private mutating func postfix() -> (Double, Bool)? {
            guard var (v, _) = primary() else { return nil }
            var isPct = false
            while case .op("%")? = peek {
                if case .ident("of")? = peek(at: 1) {
                    pos += 2; sawOperation = true
                    guard let (rhs, _) = unary() else { return nil }
                    return (v / 100 * rhs, false)
                }
                if startsOperand(peek(at: 1)) { break }
                pos += 1; sawOperation = true
                v /= 100; isPct = true
            }
            return (v, isPct)
        }

        private func startsOperand(_ t: Token?) -> Bool {
            switch t {
            case .number?, .lparen?: true
            case .ident(let name)?: name != "of"
            default: false
            }
        }

        private mutating func primary() -> (Double, Bool)? {
            switch peek {
            case .number(let n)?:
                pos += 1
                return (n, false)
            case .lparen?:
                pos += 1
                guard let (v, _) = expression(), case .rparen? = peek else { return nil }
                pos += 1
                return (v, false)
            case .ident(let name)?:
                pos += 1
                if let c = constants[name] { return (c, false) }
                guard let f = functions[name], case .lparen? = peek else { return nil }
                pos += 1
                guard let (arg, _) = expression(), case .rparen? = peek else { return nil }
                pos += 1; sawOperation = true
                let out = f(arg)
                return out.isFinite ? (out, false) : nil
            default:
                return nil
            }
        }

        private var constants: [String: Double] { ["pi": .pi, "e": M_E] }
        private var functions: [String: (Double) -> Double] {
            ["sqrt": { $0.squareRoot() }, "abs": { abs($0) }, "ln": { log($0) }, "log": { log10($0) },
             "sin": { sin($0) }, "cos": { cos($0) }, "tan": { tan($0) },
             "round": { $0.rounded() }, "floor": { floor($0) }, "ceil": { ceil($0) }]
        }
    }
}
