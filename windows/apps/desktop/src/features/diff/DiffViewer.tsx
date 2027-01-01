import { useEffect, useMemo, useState } from "react";
import { Columns2, Maximize2, Minimize2, Rows2 } from "lucide-react";
import type { DiffHunk, DiffLine, FileDiff } from "../../bridge/types";
import type { DiffViewMode } from "../../stores/appStore";
import { clickable } from "../../components/a11y";
import { tokenizeCodeLine } from "./syntaxHighlight";

function highlightTokenWithSearch(
  text: string,
  tokenClass: string,
  searchNeedle: string
) {
  if (!searchNeedle) {
    return <span className={tokenClass}>{text}</span>;
  }
  const lower = text.toLowerCase();
  const needleLower = searchNeedle.toLowerCase();
  const parts: React.ReactNode[] = [];
  let cursor = 0;
  let keyIdx = 0;
  while (cursor < text.length) {
    const hit = lower.indexOf(needleLower, cursor);
    if (hit === -1) {
      parts.push(
        <span key={keyIdx++} className={tokenClass}>
          {text.slice(cursor)}
        </span>
      );
      break;
    }
    if (hit > cursor) {
      parts.push(
        <span key={keyIdx++} className={tokenClass}>
          {text.slice(cursor, hit)}
        </span>
      );
    }
    parts.push(
      <mark key={keyIdx++} className={`diff-search-mark ${tokenClass}`}>
        {text.slice(hit, hit + needleLower.length)}
      </mark>
    );
    cursor = hit + needleLower.length;
  }
  return <>{parts}</>;
}

function renderSyntaxText(
  text: string,
  emphasized: boolean,
  lineKind: DiffLine["kind"],
  searchNeedle = ""
) {
  const tokens = tokenizeCodeLine(text);
  return (
    <span
      className={
        emphasized
          ? lineKind === "added"
            ? "diff-word-add"
            : "diff-word-del"
          : undefined
      }
    >
      {tokens.map((tok, i) => (
        <span key={i}>{highlightTokenWithSearch(tok.text, `tok-${tok.kind}`, searchNeedle)}</span>
      ))}
    </span>
  );
}

export function renderDiffLineContent(line: DiffLine, searchQuery = "") {
  const clean = line.content.replace(/\r$/, "");
  const needle = searchQuery.trim();
  if (!line.spans || line.spans.length === 0) {
    return renderSyntaxText(clean, false, line.kind, needle);
  }
  return line.spans.map((sp, i) => (
    <span key={i}>
      {renderSyntaxText(clean.slice(sp.start, sp.end), sp.emphasized, line.kind, needle)}
    </span>
  ));
}

function NoNewlineMark({ line }: { line?: DiffLine }) {
  if (!line?.noNewline) return null;
  return (
    <span className="diff-no-newline" title="The file has no line break after this line">
      No newline at end of file
    </span>
  );
}

export interface SplitPair {
  left: { line: DiffLine; index: number } | null;
  right: { line: DiffLine; index: number } | null;
}

export function buildSplitPairs(hunk: DiffHunk): SplitPair[] {
  const pairs: SplitPair[] = [];
  let i = 0;
  const lines = hunk.lines;
  while (i < lines.length) {
    const cur = lines[i];
    if (cur.kind === "context") {
      pairs.push({ left: { line: cur, index: i }, right: { line: cur, index: i } });
      i += 1;
    } else if (cur.kind === "removed") {
      const removedGroup: { line: DiffLine; index: number }[] = [];
      while (i < lines.length && lines[i].kind === "removed") {
        removedGroup.push({ line: lines[i], index: i });
        i += 1;
      }
      const addedGroup: { line: DiffLine; index: number }[] = [];
      while (i < lines.length && lines[i].kind === "added") {
        addedGroup.push({ line: lines[i], index: i });
        i += 1;
      }
      const maxLen = Math.max(removedGroup.length, addedGroup.length);
      for (let k = 0; k < maxLen; k++) {
        pairs.push({
          left: removedGroup[k] ?? null,
          right: addedGroup[k] ?? null,
        });
      }
    } else {
      pairs.push({ left: null, right: { line: cur, index: i } });
      i += 1;
    }
  }
  return pairs;
}

export function DiffViewer({
  diff,
  mode,
  zenDiff,
  canStage = false,
  onModeChange,
  onToggleZen,
  onStageHunk,
  onStageLines,
}: {
  diff: FileDiff | null;
  mode: DiffViewMode;
  zenDiff: boolean;
  canStage?: boolean;
  onModeChange: (mode: DiffViewMode) => void;
  onToggleZen: () => void;
  onStageHunk?: (hunkIndex: number) => void;
  onStageLines?: (hunkIndex: number, lineIndices: number[]) => void;
}) {
  const [selectedByHunk, setSelectedByHunk] = useState<Record<number, number[]>>({});

  useEffect(() => {
    setSelectedByHunk({});
    // Line numbers may point at other lines after a refresh, so an old selection is never kept.
  }, [diff]);

  const toggleLine = (hunkIndex: number, lineIndex: number) => {
    setSelectedByHunk((prev) => {
      const current = prev[hunkIndex] ?? [];
      const next = current.includes(lineIndex)
        ? current.filter((i) => i !== lineIndex)
        : [...current, lineIndex].sort((a, b) => a - b);
      return { ...prev, [hunkIndex]: next };
    });
  };

  const splitCellProps = (
    side: SplitPair["left"],
    hunkIndex: number,
    selected: number[]
  ): React.HTMLAttributes<HTMLDivElement> => {
    if (!canStage || !side || side.line.kind === "context") return {};
    return {
      ...clickable(() => toggleLine(hunkIndex, side.index)),
      role: "checkbox",
      "aria-checked": selected.includes(side.index),
      style: { cursor: "pointer" },
    };
  };

  const splitCache = useMemo(
    () => (diff ? diff.hunks.map((h) => buildSplitPairs(h)) : []),
    [diff]
  );

  if (!diff) {
    return (
      <div className="diff-empty">
        Select a changed file to inspect syntax-highlighted diffs, stage individual hunks, or pick specific lines.
      </div>
    );
  }

  return (
    <div className="diff-viewer">
      <div className="diff-toolbar">
        <div style={{ display: "flex", alignItems: "center", gap: 8, minWidth: 0 }}>
          <span className="mono" style={{ fontWeight: 700, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
            {diff.path}
          </span>
          {diff.staged && <span className="badge badge-emerald">Staged</span>}
          <span className="badge badge-emerald">+{diff.additions}</span>
          <span className="badge badge-rose">-{diff.deletions}</span>
        </div>

        <div style={{ display: "flex", alignItems: "center", gap: 6, flexShrink: 0 }}>
          <button
            className={`btn ${mode === "unified" ? "btn-active" : ""}`}
            style={{ padding: "4px 8px" }}
            onClick={() => onModeChange("unified")}
            title="Unified diff"
          >
            <Rows2 size={13} />
            Unified
          </button>
          <button
            className={`btn ${mode === "split" ? "btn-active" : ""}`}
            style={{ padding: "4px 8px" }}
            onClick={() => onModeChange("split")}
            title="Side-by-side diff"
          >
            <Columns2 size={13} />
            Split
          </button>
          <button
            className={`btn ${zenDiff ? "btn-active" : ""}`}
            style={{ padding: "4px 8px" }}
            onClick={onToggleZen}
            title="Toggle Zen Diff Zoom (Ctrl+Shift+Z)"
          >
            {zenDiff ? <Minimize2 size={13} /> : <Maximize2 size={13} />}
            {zenDiff ? "Restore" : "Zen"}
          </button>
        </div>
      </div>

      <div className="diff-scroll">
        {diff.isBinary ? (
          <div className="diff-empty">Binary file changed — preview not available as text.</div>
        ) : diff.hunks.length === 0 ? (
          <div className="diff-empty">No text changes to show. The file may be empty, or only its permissions changed.</div>
        ) : (
          diff.hunks.map((hunk, hIdx) => {
            const selected = selectedByHunk[hunk.index] ?? [];
            const actionWord = diff.staged ? "Unstage" : "Stage";
            return (
              <div key={hunk.index} className="diff-hunk">
                <div className="diff-hunk-header">
                  <span className="mono" style={{ fontSize: 11, color: "var(--accent-sky)" }}>
                    {hunk.header}
                  </span>
                  {canStage && (
                    <div style={{ display: "flex", gap: 6 }}>
                      {selected.length > 0 && onStageLines && (
                        <button
                          className="btn btn-primary"
                          style={{ padding: "3px 8px", fontSize: 11 }}
                          onClick={() => onStageLines(hunk.index, selected)}
                        >
                          {actionWord} {selected.length} Line{selected.length > 1 ? "s" : ""}
                        </button>
                      )}
                      {onStageHunk && (
                        <button
                          className="btn"
                          style={{ padding: "3px 8px", fontSize: 11 }}
                          onClick={() => onStageHunk(hunk.index)}
                        >
                          {actionWord} Hunk
                        </button>
                      )}
                    </div>
                  )}
                </div>

                {mode === "unified" ? (
                  <div className="diff-lines">
                    {hunk.lines.map((line, lIdx) => {
                      const selectable = canStage && line.kind !== "context";
                      const isChecked = selected.includes(lIdx);
                      return (
                        <div
                          key={lIdx}
                          className={`diff-line diff-line-${line.kind} ${isChecked ? "diff-line-selected" : ""}`}
                          {...(selectable
                            ? {
                                ...clickable(() => toggleLine(hunk.index, lIdx)),
                                role: "checkbox",
                                "aria-checked": isChecked,
                              }
                            : {})}
                          style={{ cursor: selectable ? "pointer" : "default" }}
                        >
                          <span className="diff-gutter">
                            {selectable ? (isChecked ? "☑" : "☐") : ""}
                          </span>
                          <span className="diff-lineno">{line.oldLineNo ?? ""}</span>
                          <span className="diff-lineno">{line.newLineNo ?? ""}</span>
                          <span className="diff-sign">
                            {line.kind === "added" ? "+" : line.kind === "removed" ? "-" : " "}
                          </span>
                          <span className="diff-code mono">{renderDiffLineContent(line)}<NoNewlineMark line={line} /></span>
                        </div>
                      );
                    })}
                  </div>
                ) : (
                  <div className="diff-split-grid">
                    {splitCache[hIdx]?.map((pair, pIdx) => (
                      <div key={pIdx} className="diff-split-row">
                        <div
                          className={`diff-split-cell ${
                            pair.left ? `diff-line-${pair.left.line.kind}` : "diff-line-empty"
                          } ${
                            pair.left && selected.includes(pair.left.index)
                              ? "diff-line-selected"
                              : ""
                          }`}
                          {...splitCellProps(pair.left, hunk.index, selected)}
                        >
                          <span className="diff-gutter" aria-hidden="true">
                            {canStage && pair.left && pair.left.line.kind !== "context"
                              ? selected.includes(pair.left.index)
                                ? "☑"
                                : "☐"
                              : ""}
                          </span>
                          <span className="diff-lineno">{pair.left?.line.oldLineNo ?? ""}</span>
                          <span className="diff-code mono">
                            {pair.left ? renderDiffLineContent(pair.left.line) : ""}
                            <NoNewlineMark line={pair.left?.line} />
                          </span>
                        </div>
                        <div
                          className={`diff-split-cell ${
                            pair.right ? `diff-line-${pair.right.line.kind}` : "diff-line-empty"
                          } ${
                            pair.right && selected.includes(pair.right.index)
                              ? "diff-line-selected"
                              : ""
                          }`}
                          {...splitCellProps(pair.right, hunk.index, selected)}
                        >
                          <span className="diff-gutter" aria-hidden="true">
                            {canStage && pair.right && pair.right.line.kind !== "context"
                              ? selected.includes(pair.right.index)
                                ? "☑"
                                : "☐"
                              : ""}
                          </span>
                          <span className="diff-lineno">{pair.right?.line.newLineNo ?? ""}</span>
                          <span className="diff-code mono">
                            {pair.right ? renderDiffLineContent(pair.right.line) : ""}
                            <NoNewlineMark line={pair.right?.line} />
                          </span>
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            );
          })
        )}
      </div>
    </div>
  );
}
