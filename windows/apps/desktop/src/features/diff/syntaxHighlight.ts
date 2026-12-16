export type TokenKind = "plain" | "keyword" | "string" | "comment" | "number" | "type";

export interface SyntaxToken {
  text: string;
  kind: TokenKind;
}

const KEYWORDS = new Set([
  "const",
  "let",
  "var",
  "fn",
  "pub",
  "struct",
  "enum",
  "impl",
  "trait",
  "mod",
  "use",
  "crate",
  "match",
  "if",
  "else",
  "for",
  "while",
  "loop",
  "return",
  "async",
  "await",
  "function",
  "export",
  "import",
  "from",
  "type",
  "interface",
  "class",
  "extends",
  "implements",
  "def",
  "in",
  "as",
  "true",
  "false",
  "null",
  "None",
  "Some",
  "Ok",
  "Err",
  "self",
  "mut",
]);

const TOKEN_RE =
  /(\/\/.*$|#.*$|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`|\b\d+(?:\.\d+)?\b|\b[A-Za-z_][A-Za-z0-9_]*\b)/gm;

export function tokenizeCodeLine(line: string): SyntaxToken[] {
  const clean = line.replace(/\r$/, "");
  if (!clean) return [{ text: "", kind: "plain" }];

  const tokens: SyntaxToken[] = [];
  let cursor = 0;

  TOKEN_RE.lastIndex = 0;
  let match: RegExpExecArray | null;
  while ((match = TOKEN_RE.exec(clean)) !== null) {
    if (match.index > cursor) {
      tokens.push({ text: clean.slice(cursor, match.index), kind: "plain" });
    }
    const word = match[0];
    let kind: TokenKind = "plain";
    if (word.startsWith("//") || word.startsWith("#")) {
      kind = "comment";
    } else if (word.startsWith('"') || word.startsWith("'") || word.startsWith("`")) {
      kind = "string";
    } else if (/^\d/.test(word)) {
      kind = "number";
    } else if (KEYWORDS.has(word)) {
      kind = "keyword";
    } else if (/^[A-Z][A-Za-z0-9_]*$/.test(word)) {
      kind = "type";
    }
    tokens.push({ text: word, kind });
    cursor = match.index + word.length;
  }

  if (cursor < clean.length) {
    tokens.push({ text: clean.slice(cursor), kind: "plain" });
  }
  return tokens;
}
