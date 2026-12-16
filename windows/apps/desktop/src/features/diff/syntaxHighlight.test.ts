import { describe, expect, it } from "vitest";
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
