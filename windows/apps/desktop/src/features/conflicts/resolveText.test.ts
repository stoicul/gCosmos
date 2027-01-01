import { describe, expect, it } from "vitest";
import type { ConflictFileDetail } from "../../bridge/types";
import { buildResolvedText } from "./resolveText";

const detail: ConflictFileDetail = {
  path: "a.txt",
  conflictCount: 1,
  oursBlame: null,
  theirsBlame: null,
  textResolvable: true,
  oursExists: true,
  theirsExists: true,
  segments: [
    { kind: "clean", text: "top" },
    {
      kind: "conflict",
      id: "c1",
      startLine: 2,
      oursLabel: "HEAD",
      theirsLabel: "feat",
      oursLines: "",
      oursEmpty: true,
      baseLines: "old",
      theirsLines: "new",
      theirsEmpty: false,
      trivialSuggestion: null,
    },
    { kind: "clean", text: "bottom\n" },
  ],
};

describe("buildResolvedText", () => {
  it("counts blocks nobody decided instead of picking a side", () => {
    expect(buildResolvedText(detail, {}, {}).undecided).toBe(1);
  });

  it("leaves no blank line where a side deleted the block", () => {
    expect(buildResolvedText(detail, { c1: "ours" }, {})).toEqual({
      text: "top\nbottom\n",
      undecided: 0,
    });
    expect(buildResolvedText(detail, { c1: "both-ot" }, {}).text).toBe("top\nnew\nbottom\n");
  });

  it("uses the custom text", () => {
    expect(buildResolvedText(detail, { c1: "custom" }, { c1: "mine" }).text).toBe(
      "top\nmine\nbottom\n"
    );
  });
});
