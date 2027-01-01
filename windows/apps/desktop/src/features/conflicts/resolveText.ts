import type { ConflictFileDetail } from "../../bridge/types";

export type BlockChoice = "ours" | "theirs" | "both-ot" | "both-to" | "custom";

/**
 * Builds the resolved file from the chosen blocks. Blocks without a choice are counted instead of
 * silently falling back to one side.
 */
export function buildResolvedText(
  detail: ConflictFileDetail,
  choices: Record<string, BlockChoice | undefined>,
  customTexts: Record<string, string>
): { text: string; undecided: number } {
  const parts: string[] = [];
  let undecided = 0;
  for (const seg of detail.segments) {
    if (seg.kind === "clean") {
      parts.push(seg.text);
      continue;
    }
    // A side that deleted the block adds nothing, not even a blank line.
    const ours = seg.oursEmpty ? [] : [seg.oursLines];
    const theirs = seg.theirsEmpty ? [] : [seg.theirsLines];
    switch (choices[seg.id]) {
      case "ours":
        parts.push(...ours);
        break;
      case "theirs":
        parts.push(...theirs);
        break;
      case "both-ot":
        parts.push(...ours, ...theirs);
        break;
      case "both-to":
        parts.push(...theirs, ...ours);
        break;
      case "custom": {
        const custom = customTexts[seg.id] ?? "";
        if (custom !== "") parts.push(custom);
        break;
      }
      default:
        undecided += 1;
    }
  }
  return { text: parts.join("\n"), undecided };
}
