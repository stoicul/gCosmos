import { describe, expect, it } from "vitest";
import { computeFoldRegions } from "./FullFileDiffModal";
import { tokenizeCodeLine } from "./syntaxHighlight";

describe("tokenizeCodeLine", () => {
  it("highlights keywords, types, strings, numbers, and comments", () => {
    const tokens = tokenizeCodeLine('pub fn count() -> usize { let x = 42; return "ok"; } // end');
    expect(tokens.some((t) => t.text === "pub" && t.kind === "keyword")).toBe(true);
    expect(tokens.some((t) => t.text === "42" && t.kind === "number")).toBe(true);
    expect(tokens.some((t) => t.text === '"ok"' && t.kind === "string")).toBe(true);
    expect(tokens.some((t) => t.text === "// end" && t.kind === "comment")).toBe(true);
  });
});

describe("computeFoldRegions", () => {
  it("detects brace-delimited code blocks while ignoring braces inside strings/comments", () => {
    const lines = [
      "function outer() {",
      '  const s = "{ not a block }"; // { also ignored }',
      "  if (true) {",
      "    return 1;",
      "  }",
      "}",
    ];
    expect(computeFoldRegions(lines)).toEqual({
      0: 5,
      2: 4,
    });
  });

  it("falls back to indentation-based folding for Python-like files", () => {
    const lines = [
      "def greet(name):",
      "    msg = f'hi {name}'",
      "    if msg:",
      "        print(msg)",
      "        x = 1",
      "    return msg",
      "",
      "def other():",
      "    return 1",
    ];
    const folds = computeFoldRegions(lines);
    expect(folds[0]).toBe(5);
    expect(folds[2]).toBe(4);
  });
});
