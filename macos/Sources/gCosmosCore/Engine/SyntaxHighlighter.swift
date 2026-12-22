import Foundation
import SwiftUI

public enum SyntaxTokenKind: Sendable {
    case plain
    case keyword
    case string
    case comment
    case number
    case typeName
}

public struct SyntaxToken: Sendable {
    public let text: String
    public let kind: SyntaxTokenKind
}

public enum SyntaxHighlighter {
    private static let keywords: Set<String> = [
        "fn", "let", "mut", "const", "var", "function", "return", "if", "else", "for", "while",
        "loop", "match", "switch", "case", "break", "continue", "pub", "use", "mod", "import",
        "export", "from", "async", "await", "struct", "enum", "impl", "trait", "type",
        "interface", "class", "extends", "true", "false", "null", "nil", "None", "Some", "Ok",
        "Err", "self", "Self", "super", "try", "catch", "throw", "throws", "func", "guard", "in", "where",
    ]

    public static func tokenize(_ line: String) -> [SyntaxToken] {
        if line.isEmpty { return [] }
        let chars = Array(line)
        let n = chars.count
        var tokens: [SyntaxToken] = []
        var i = 0

        while i < n {
            let ch = chars[i]

            if ch == "/" && i + 1 < n && chars[i + 1] == "/" {
                tokens.append(SyntaxToken(text: String(chars[i...]), kind: .comment))
                break
            }

            if ch == "#" && (i == 0 || chars[i - 1].isWhitespace) {
                tokens.append(SyntaxToken(text: String(chars[i...]), kind: .comment))
                break
            }

            if ch == "\"" || ch == "'" || ch == "`" {
                let quote = ch
                var j = i + 1
                while j < n {
                    if chars[j] == "\\" {
                        j += 2
                        continue
                    }
                    if chars[j] == quote {
                        j += 1
                        break
                    }
                    j += 1
                }
                tokens.append(SyntaxToken(text: String(chars[i..<j]), kind: .string))
                i = j
                continue
            }

            if ch.isNumber && (i == 0 || !chars[i - 1].isLetter) {
                var j = i + 1
                while j < n && (chars[j].isNumber || chars[j] == "." || chars[j] == "x" || chars[j] == "_" || ("a"..."f").contains(chars[j].lowercased().first ?? "z")) {
                    j += 1
                }
                tokens.append(SyntaxToken(text: String(chars[i..<j]), kind: .number))
                i = j
                continue
            }

            if ch.isLetter || ch == "_" {
                var j = i + 1
                while j < n && (chars[j].isLetter || chars[j].isNumber || chars[j] == "_") {
                    j += 1
                }
                let word = String(chars[i..<j])
                let kind: SyntaxTokenKind
                if keywords.contains(word) {
                    kind = .keyword
                } else if let first = word.first, first.isUppercase {
                    kind = .typeName
                } else {
                    kind = .plain
                }
                tokens.append(SyntaxToken(text: word, kind: kind))
                i = j
                continue
            }

            var j = i + 1
            while j < n {
                let c = chars[j]
                if c.isLetter || c.isNumber || c == "_" || c == "\"" || c == "'" || c == "`" || (c == "/" && j + 1 < n && chars[j + 1] == "/") {
                    break
                }
                j += 1
            }
            tokens.append(SyntaxToken(text: String(chars[i..<j]), kind: .plain))
            i = j
        }

        return tokens
    }

    public static func attributedLine(
        _ text: String,
        spans: [WordSpan],
        lineKind: DiffLineKind,
        baseTextColor: Color,
        isLightTheme: Bool,
        searchQuery: String = ""
    ) -> AttributedString {
        if text.count > 1500 {
            var plain = AttributedString(String(text.prefix(1500)) + " …")
            plain.foregroundColor = baseTextColor
            return plain
        }
        var result = AttributedString()
        if spans.isEmpty {
            appendSyntaxTokens(text, emphasized: false, lineKind: lineKind, baseTextColor: baseTextColor, isLightTheme: isLightTheme, into: &result)
        } else {
            let chars = Array(text)
            for sp in spans {
                let start = max(0, min(sp.start, chars.count))
                let end = max(start, min(sp.end, chars.count))
                if start < end {
                    let sub = String(chars[start..<end])
                    appendSyntaxTokens(sub, emphasized: sp.emphasized, lineKind: lineKind, baseTextColor: baseTextColor, isLightTheme: isLightTheme, into: &result)
                }
            }
        }

        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            var searchStart = result.startIndex
            while searchStart < result.endIndex,
                  let range = result[searchStart...].range(of: needle, options: [.caseInsensitive]) {
                result[range].backgroundColor = Color(hex: "#F59E0B", alpha: 0.42)
                result[range].foregroundColor = isLightTheme ? Color(hex: "#0F172A") : Color(hex: "#FEF3C7")
                searchStart = range.upperBound
            }
        }
        return result
    }

    private static func appendSyntaxTokens(
        _ text: String,
        emphasized: Bool,
        lineKind: DiffLineKind,
        baseTextColor: Color,
        isLightTheme: Bool,
        into out: inout AttributedString
    ) {
        let tokens = tokenize(text)
        for tok in tokens {
            var part = AttributedString(tok.text)
            part.foregroundColor = tokenColor(tok.kind, baseTextColor: baseTextColor, isLightTheme: isLightTheme)
            if emphasized {
                part.backgroundColor = lineKind == .added
                    ? Color(hex: "#34D399", alpha: 0.34)
                    : Color(hex: "#F43F5E", alpha: 0.34)
            }
            out.append(part)
        }
    }

    private static func tokenColor(_ kind: SyntaxTokenKind, baseTextColor: Color, isLightTheme: Bool) -> Color {
        switch kind {
        case .plain:
            return baseTextColor
        case .keyword:
            return isLightTheme ? Color(hex: "#7C3AED") : Color(hex: "#C084FC")
        case .string:
            return isLightTheme ? Color(hex: "#047857") : Color(hex: "#34D399")
        case .comment:
            return isLightTheme ? Color(hex: "#64748B") : Color(hex: "#64748B")
        case .number:
            return isLightTheme ? Color(hex: "#C2410C") : Color(hex: "#FBBF24")
        case .typeName:
            return isLightTheme ? Color(hex: "#0369A1") : Color(hex: "#38BDF8")
        }
    }
}
