import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  ArrowDown,
  ArrowUp,
  ChevronDown,
  ChevronRight,
  ChevronUp,
  Columns2,
  Eye,
  FileCode2,
  FoldVertical,
  Rows2,
  Search,
  X,
} from "lucide-react";
import type { DiffLine, FileDiff } from "../../bridge/types";
import type { DiffViewMode } from "../../stores/appStore";
import { buildSplitPairs, renderDiffLineContent, type SplitPair } from "./DiffViewer";

interface FullFileDiffModalProps {
  filePath: string;
  oid: string;
  diff: FileDiff | null;
  loading: boolean;
  error: string | null;
  mode: DiffViewMode;
  onModeChange: (mode: DiffViewMode) => void;
  onClose: () => void;
}

export function computeFoldRegions(contents: string[]): Record<number, number> {
  const braceFolds: Record<number, number> = {};
  const stack: number[] = [];
  let totalBraces = 0;

  for (let idx = 0; idx < contents.length; idx++) {
    const raw = contents[idx];
    let inSingle = false;
    let inDouble = false;
    let inBacktick = false;
    let escaped = false;
    for (let i = 0; i < raw.length; i++) {
      const ch = raw[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch === "\\") {
        escaped = true;
        continue;
      }
      if (!inSingle && !inDouble && !inBacktick && ch === "/" && raw[i + 1] === "/") {
        break;
      }
      if (ch === "'" && !inDouble && !inBacktick) inSingle = !inSingle;
      else if (ch === '"' && !inSingle && !inBacktick) inDouble = !inDouble;
      else if (ch === "`" && !inSingle && !inDouble) inBacktick = !inBacktick;
      else if (!inSingle && !inDouble && !inBacktick) {
        if (ch === "{") {
          totalBraces += 1;
          stack.push(idx);
        } else if (ch === "}") {
          const start = stack.pop();
          if (start !== undefined && idx - start >= 2) {
            braceFolds[start] = idx;
          }
        }
      }
    }
  }

  if (totalBraces >= 2 || Object.keys(braceFolds).length >= 1) {
    return braceFolds;
  }

  const indentFolds: Record<number, number> = {};
  const indentOf = (s: string): number | null => {
    if (!s.trim()) return null;
    let count = 0;
    for (let i = 0; i < s.length; i++) {
      if (s[i] === " ") count += 1;
      else if (s[i] === "\t") count += 4;
      else break;
    }
    return count;
  };

  for (let i = 0; i < contents.length; i++) {
    const baseIndent = indentOf(contents[i]);
    if (baseIndent === null) continue;
    let nextIdx: number | null = null;
    for (let k = i + 1; k < contents.length; k++) {
      if (indentOf(contents[k]) !== null) {
        nextIdx = k;
        break;
      }
    }
    if (nextIdx === null) continue;
    const nextIndent = indentOf(contents[nextIdx]);
    if (nextIndent === null || nextIndent <= baseIndent) continue;

    let endIdx = nextIdx;
    for (let m = nextIdx + 1; m < contents.length; m++) {
      const ind = indentOf(contents[m]);
      if (ind !== null) {
        if (ind <= baseIndent) break;
        endIdx = m;
      }
    }
    if (endIdx - i >= 2) {
      indentFolds[i] = endIdx;
    }
  }
  return indentFolds;
}

type DisplayItem =
  | { kind: "row"; rawIdx: number }
  | {
      kind: "unchanged";
      id: string;
      startRaw: number;
      endRaw: number;
      startLineNo: number;
      endLineNo: number;
      count: number;
    };

export function FullFileDiffModal({
  filePath,
  oid,
  diff,
  loading,
  error,
  mode,
  onModeChange,
  onClose,
}: FullFileDiffModalProps) {
  const [localMode, setLocalMode] = useState<DiffViewMode>(mode);
  const [searchText, setSearchText] = useState("");
  const [activeMatchIdx, setActiveMatchIdx] = useState(0);
  const [currentChangeIdx, setCurrentChangeIdx] = useState(0);
  const [hideUnchanged, setHideUnchanged] = useState(false);
  const [expandedUnchangedIds, setExpandedUnchangedIds] = useState<Record<string, boolean>>({});
  const [collapsedBlockStarts, setCollapsedBlockStarts] = useState<Record<number, boolean>>({});

  const lineRefs = useRef<Record<number, HTMLDivElement | null>>({});
  const searchInputRef = useRef<HTMLInputElement | null>(null);
  const pendingScrollRowRef = useRef<number | null>(null);

  useEffect(() => {
    setLocalMode(mode);
  }, [mode]);

  const setViewMode = (next: DiffViewMode) => {
    setLocalMode(next);
    onModeChange(next);
  };

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        e.preventDefault();
        onClose();
      } else if ((e.ctrlKey || e.metaKey) && e.code === "KeyF") {
        e.preventDefault();
        searchInputRef.current?.focus();
        searchInputRef.current?.select();
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [onClose]);

  const flatUnifiedLines = useMemo<DiffLine[]>(() => {
    if (!diff) return [];
    return diff.hunks.flatMap((h) => h.lines);
  }, [diff]);

  const flatSplitPairs = useMemo<SplitPair[]>(() => {
    if (!diff) return [];
    return diff.hunks.flatMap((h) => buildSplitPairs(h));
  }, [diff]);

  const totalRawCount = localMode === "unified" ? flatUnifiedLines.length : flatSplitPairs.length;

  const isChangedRow = useCallback(
    (idx: number) => {
      if (localMode === "unified") {
        return flatUnifiedLines[idx]?.kind !== "context";
      }
      const p = flatSplitPairs[idx];
      return Boolean(p && (p.left?.line.kind !== "context" || p.right?.line.kind !== "context"));
    },
    [localMode, flatUnifiedLines, flatSplitPairs]
  );

  const displayLineNo = useCallback(
    (idx: number) => {
      if (localMode === "unified") {
        const l = flatUnifiedLines[idx];
        return l?.newLineNo ?? l?.oldLineNo ?? idx + 1;
      }
      const p = flatSplitPairs[idx];
      return p?.right?.line.newLineNo ?? p?.left?.line.oldLineNo ?? idx + 1;
    },
    [localMode, flatUnifiedLines, flatSplitPairs]
  );

  const foldRegions = useMemo<Record<number, number>>(() => {
    const contents =
      localMode === "unified"
        ? flatUnifiedLines.map((l) => l.content.replace(/\r$/, ""))
        : flatSplitPairs.map((p) => (p.right ?? p.left)?.line.content.replace(/\r$/, "") ?? "");
    return computeFoldRegions(contents);
  }, [localMode, flatUnifiedLines, flatSplitPairs]);

  const changeAnchors = useMemo<number[]>(() => {
    const anchors: number[] = [];
    let inRun = false;
    for (let i = 0; i < totalRawCount; i++) {
      if (!isChangedRow(i)) {
        inRun = false;
      } else if (!inRun) {
        inRun = true;
        anchors.push(i);
      }
    }
    return anchors;
  }, [totalRawCount, isChangedRow]);

  const trimmedSearch = searchText.trim().toLowerCase();
  const searchMatchRows = useMemo<number[]>(() => {
    if (!trimmedSearch) return [];
    const rows: number[] = [];
    for (let i = 0; i < totalRawCount; i++) {
      if (localMode === "unified") {
        if (flatUnifiedLines[i].content.toLowerCase().includes(trimmedSearch)) {
          rows.push(i);
        }
      } else {
        const p = flatSplitPairs[i];
        const hitLeft = p.left?.line.content.toLowerCase().includes(trimmedSearch) ?? false;
        const hitRight = p.right?.line.content.toLowerCase().includes(trimmedSearch) ?? false;
        if (hitLeft || hitRight) rows.push(i);
      }
    }
    return rows;
  }, [trimmedSearch, totalRawCount, localMode, flatUnifiedLines, flatSplitPairs]);

  const searchMatchSet = useMemo(() => new Set(searchMatchRows), [searchMatchRows]);
  const activeSearchRawIdx =
    searchMatchRows.length > 0
      ? searchMatchRows[Math.min(activeMatchIdx, searchMatchRows.length - 1)]
      : null;

  const { displayItems, unchangedRanges } = useMemo(() => {
    const nearChange = new Array<boolean>(totalRawCount).fill(false);
    if (hideUnchanged) {
      for (let i = 0; i < totalRawCount; i++) {
        if (isChangedRow(i)) {
          const lo = Math.max(0, i - 4);
          const hi = Math.min(totalRawCount - 1, i + 4);
          for (let j = lo; j <= hi; j++) nearChange[j] = true;
        }
      }
    }

    const ranges: { id: string; start: number; end: number }[] = [];
    const startMap = new Map<number, { id: string; start: number; end: number }>();
    if (hideUnchanged) {
      let i = 0;
      while (i < totalRawCount) {
        if (!nearChange[i] && !isChangedRow(i)) {
          let j = i;
          while (j + 1 < totalRawCount && !nearChange[j + 1] && !isChangedRow(j + 1)) {
            j += 1;
          }
          if (j - i + 1 >= 8) {
            const id = `unchanged-${i}-${j}`;
            const entry = { id, start: i, end: j };
            ranges.push(entry);
            if (!expandedUnchangedIds[id]) {
              startMap.set(i, entry);
            }
          }
          i = j + 1;
        } else {
          i += 1;
        }
      }
    }

    const items: DisplayItem[] = [];
    let idx = 0;
    while (idx < totalRawCount) {
      const span = startMap.get(idx);
      if (span) {
        items.push({
          kind: "unchanged",
          id: span.id,
          startRaw: span.start,
          endRaw: span.end,
          startLineNo: displayLineNo(span.start),
          endLineNo: displayLineNo(span.end),
          count: span.end - span.start + 1,
        });
        idx = span.end + 1;
        continue;
      }
      items.push({ kind: "row", rawIdx: idx });
      const foldEnd = foldRegions[idx];
      if (collapsedBlockStarts[idx] && foldEnd !== undefined && foldEnd > idx) {
        idx = foldEnd + 1;
      } else {
        idx += 1;
      }
    }
    return { displayItems: items, unchangedRanges: ranges };
  }, [
    totalRawCount,
    hideUnchanged,
    isChangedRow,
    displayLineNo,
    expandedUnchangedIds,
    foldRegions,
    collapsedBlockStarts,
  ]);

  const revealAndScroll = useCallback(
    (rawIdx: number, behavior: ScrollBehavior = "smooth") => {
      // Unfold any collapsed code block containing rawIdx
      setCollapsedBlockStarts((prev) => {
        let changed = false;
        const next = { ...prev };
        for (const [startStr, end] of Object.entries(foldRegions)) {
          const start = Number(startStr);
          if (prev[start] && rawIdx > start && rawIdx <= end) {
            delete next[start];
            changed = true;
          }
        }
        return changed ? next : prev;
      });
      // Unfold any unchanged section containing rawIdx
      setExpandedUnchangedIds((prev) => {
        let changed = false;
        const next = { ...prev };
        for (const span of unchangedRanges) {
          if (!prev[span.id] && rawIdx >= span.start && rawIdx <= span.end) {
            next[span.id] = true;
            changed = true;
          }
        }
        return changed ? next : prev;
      });

      pendingScrollRowRef.current = rawIdx;
      requestAnimationFrame(() => {
        requestAnimationFrame(() => {
          const targetIdx = Math.max(0, rawIdx - 3);
          const el = lineRefs.current[targetIdx] ?? lineRefs.current[rawIdx];
          el?.scrollIntoView({ block: "start", behavior });
        });
      });
    },
    [foldRegions, unchangedRanges]
  );

  useEffect(() => {
    setCollapsedBlockStarts({});
    setExpandedUnchangedIds({});
    setSearchText("");
    setActiveMatchIdx(0);
    setCurrentChangeIdx(0);
  }, [oid, filePath]);

  useEffect(() => {
    setCurrentChangeIdx(0);
    if (loading || !diff || changeAnchors.length === 0) return;
    revealAndScroll(changeAnchors[0], "auto");
  }, [loading, diff, localMode]);

  useEffect(() => {
    setActiveMatchIdx(0);
    if (searchMatchRows.length > 0) {
      revealAndScroll(searchMatchRows[0], "smooth");
    }
  }, [searchText]);

  const jumpChange = (delta: number) => {
    if (changeAnchors.length === 0) return;
    const next = (currentChangeIdx + delta + changeAnchors.length) % changeAnchors.length;
    setCurrentChangeIdx(next);
    revealAndScroll(changeAnchors[next]);
  };

  const jumpMatch = (delta: number) => {
    if (searchMatchRows.length === 0) return;
    const next = (activeMatchIdx + delta + searchMatchRows.length) % searchMatchRows.length;
    setActiveMatchIdx(next);
    revealAndScroll(searchMatchRows[next]);
  };

  const toggleFold = (startIdx: number) => {
    setCollapsedBlockStarts((prev) => {
      const next = { ...prev };
      if (next[startIdx]) delete next[startIdx];
      else next[startIdx] = true;
      return next;
    });
  };

  const hasAnyFoldedBlock = Object.keys(collapsedBlockStarts).length > 0;
  const toggleAllBlocks = () => {
    if (hasAnyFoldedBlock) {
      setCollapsedBlockStarts({});
      return;
    }
    const next: Record<number, boolean> = {};
    const safeStarts: number[] = [];
    for (const [startStr, end] of Object.entries(foldRegions)) {
      const start = Number(startStr);
      let hasChange = false;
      for (let r = start + 1; r <= Math.min(end, totalRawCount - 1); r++) {
        if (isChangedRow(r)) {
          hasChange = true;
          break;
        }
      }
      if (!hasChange) safeStarts.push(start);
    }
    const chosen = safeStarts.length > 0 ? safeStarts : Object.keys(foldRegions).map(Number);
    for (const s of chosen) next[s] = true;
    setCollapsedBlockStarts(next);
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div
        className="modal-card full-file-diff-modal"
        onClick={(e) => e.stopPropagation()}
        role="dialog"
        aria-label={`Full file diff for ${filePath}`}
      >
        <div className="topbar" style={{ borderBottom: "1px solid var(--border-subtle)" }}>
          <div style={{ display: "flex", alignItems: "center", gap: 8, minWidth: 0 }}>
            <FileCode2 size={16} color="var(--accent-sky)" />
            <strong
              className="mono"
              style={{
                fontSize: 12.5,
                overflow: "hidden",
                textOverflow: "ellipsis",
                whiteSpace: "nowrap",
              }}
              title={filePath}
            >
              {filePath}
            </strong>
            <span className="badge badge-violet mono">{oid.slice(0, 7)}</span>
            {diff && (
              <>
                <span className="badge badge-emerald">+{diff.additions}</span>
                <span className="badge badge-rose">-{diff.deletions}</span>
              </>
            )}
            <span className="badge badge-sky">{totalRawCount} lines</span>
          </div>

          <button type="button" className="btn" onClick={onClose} title="Close (Esc)">
            <X size={14} />
          </button>
        </div>

        {/* Code-Editor Toolbar */}
        <div className="full-file-toolbar">
          <div style={{ display: "flex", alignItems: "center", gap: 6, flexWrap: "wrap" }}>
            <div className="full-file-search-box">
              <Search size={12} color="var(--text-muted)" />
              <input
                ref={searchInputRef}
                value={searchText}
                onChange={(e) => setSearchText(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Enter") {
                    e.preventDefault();
                    jumpMatch(e.shiftKey ? -1 : 1);
                  }
                }}
                placeholder="Find in file (Ctrl+F)..."
              />
              {searchText && (
                <>
                  <span
                    className="mono"
                    style={{
                      fontSize: 10.5,
                      color: searchMatchRows.length === 0 ? "var(--accent-rose)" : "var(--accent-sky)",
                    }}
                  >
                    {searchMatchRows.length === 0
                      ? "0"
                      : `${Math.min(activeMatchIdx + 1, searchMatchRows.length)}/${searchMatchRows.length}`}
                  </span>
                  <button
                    type="button"
                    className="btn-icon"
                    title="Clear search"
                    onClick={() => {
                      setSearchText("");
                      setActiveMatchIdx(0);
                    }}
                  >
                    <X size={11} />
                  </button>
                </>
              )}
            </div>

            {searchMatchRows.length > 0 && (
              <>
                <button
                  type="button"
                  className="btn"
                  style={{ padding: "3px 7px" }}
                  title="Previous match (Shift+Enter)"
                  onClick={() => jumpMatch(-1)}
                >
                  <ChevronUp size={13} />
                </button>
                <button
                  type="button"
                  className="btn"
                  style={{ padding: "3px 7px" }}
                  title="Next match (Enter)"
                  onClick={() => jumpMatch(1)}
                >
                  <ChevronDown size={13} />
                </button>
              </>
            )}

            <div className="toolbar-vsep" />

            {changeAnchors.length > 0 ? (
              <>
                <span className="mono" style={{ fontSize: 11, color: "var(--text-secondary)" }}>
                  {Math.min(currentChangeIdx + 1, changeAnchors.length)}/{changeAnchors.length} edits
                </span>
                <button
                  type="button"
                  className="btn"
                  style={{ padding: "3px 8px", fontSize: 11 }}
                  onClick={() => jumpChange(-1)}
                >
                  <ArrowUp size={12} /> Prev
                </button>
                <button
                  type="button"
                  className="btn"
                  style={{ padding: "3px 8px", fontSize: 11 }}
                  onClick={() => jumpChange(1)}
                >
                  <ArrowDown size={12} /> Next
                </button>
              </>
            ) : (
              <span style={{ fontSize: 11, color: "var(--text-muted)" }}>
                {loading ? "Loading full file..." : "No textual line changes"}
              </span>
            )}
          </div>

          <div style={{ display: "flex", alignItems: "center", gap: 6, flexShrink: 0 }}>
            <button
              type="button"
              className={`btn ${hideUnchanged ? "btn-active" : ""}`}
              style={{ padding: "4px 8px", fontSize: 11 }}
              title="Collapse long unchanged regions around edits"
              onClick={() => {
                setHideUnchanged((v) => !v);
                setExpandedUnchangedIds({});
              }}
            >
              {hideUnchanged ? <Eye size={12} /> : <FoldVertical size={12} />}
              {hideUnchanged ? "Show Full File" : "Hide Unchanged"}
            </button>

            {Object.keys(foldRegions).length > 0 && (
              <button
                type="button"
                className={`btn ${hasAnyFoldedBlock ? "btn-active" : ""}`}
                style={{ padding: "4px 8px", fontSize: 11 }}
                title="Collapse unchanged code blocks or expand all blocks"
                onClick={toggleAllBlocks}
              >
                {hasAnyFoldedBlock ? <ChevronDown size={12} /> : <ChevronRight size={12} />}
                {hasAnyFoldedBlock ? "Expand Blocks" : "Fold Blocks"}
              </button>
            )}

            <button
              type="button"
              className={`btn ${localMode === "unified" ? "btn-active" : ""}`}
              style={{ padding: "4px 8px" }}
              onClick={() => setViewMode("unified")}
            >
              <Rows2 size={13} />
              Unified
            </button>
            <button
              type="button"
              className={`btn ${localMode === "split" ? "btn-active" : ""}`}
              style={{ padding: "4px 8px" }}
              onClick={() => setViewMode("split")}
            >
              <Columns2 size={13} />
              Split
            </button>
          </div>
        </div>

        {localMode === "split" && !loading && diff && !diff.isBinary && diff.hunks.length > 0 && (
          <div className="full-file-split-header">
            <div>ORIGINAL (BEFORE)</div>
            <div>MODIFIED (AFTER)</div>
          </div>
        )}

        <div className="full-file-body-wrap">
          <div className="diff-scroll" style={{ flex: 1, minHeight: 0, minWidth: 0 }}>
            {loading ? (
              <div className="diff-empty">Loading full file diff...</div>
            ) : error ? (
              <div className="diff-empty" style={{ color: "#FDA4AF" }}>
                {error}
              </div>
            ) : !diff ? (
              <div className="diff-empty">No diff available.</div>
            ) : diff.isBinary ? (
              <div className="diff-empty">Binary file changed — preview not available as text.</div>
            ) : diff.hunks.length === 0 ? (
              <div className="diff-empty">No textual content available for this file.</div>
            ) : localMode === "unified" ? (
              <div className="diff-lines">
                {displayItems.map((item) => {
                  if (item.kind === "unchanged") {
                    return (
                      <button
                        key={item.id}
                        type="button"
                        className="unchanged-fold-bar"
                        onClick={() =>
                          setExpandedUnchangedIds((prev) => ({ ...prev, [item.id]: true }))
                        }
                      >
                        <span>
                          ⋯ {item.count} unchanged lines (lines {item.startLineNo}–{item.endLineNo})
                        </span>
                        <span style={{ color: "var(--accent-sky)", fontWeight: 600 }}>
                          Click to expand
                        </span>
                      </button>
                    );
                  }

                  const rawIdx = item.rawIdx;
                  const line = flatUnifiedLines[rawIdx];
                  const foldEnd = foldRegions[rawIdx];
                  const isFolded = Boolean(collapsedBlockStarts[rawIdx]);
                  let foldedHasChanges = false;
                  if (isFolded && foldEnd !== undefined) {
                    for (let r = rawIdx + 1; r <= Math.min(foldEnd, totalRawCount - 1); r++) {
                      if (isChangedRow(r)) {
                        foldedHasChanges = true;
                        break;
                      }
                    }
                  }
                  const isActiveMatch = activeSearchRawIdx === rawIdx;
                  return (
                    <div
                      key={`u-${rawIdx}`}
                      ref={(el) => {
                        lineRefs.current[rawIdx] = el;
                      }}
                      className={`diff-line full-file-diff-line diff-line-${line.kind} ${
                        isActiveMatch ? "diff-line-active-match" : ""
                      }`}
                    >
                      <span className={`diff-stripe diff-stripe-${line.kind}`} />
                      <span className="diff-fold-gutter">
                        {foldEnd !== undefined ? (
                          <button
                            type="button"
                            className="fold-chevron-btn"
                            title={isFolded ? "Expand block" : "Collapse block"}
                            onClick={() => toggleFold(rawIdx)}
                          >
                            {isFolded ? <ChevronRight size={11} /> : <ChevronDown size={11} />}
                          </button>
                        ) : null}
                      </span>
                      <span className="diff-lineno">{line.oldLineNo ?? ""}</span>
                      <span className="diff-lineno">{line.newLineNo ?? ""}</span>
                      <span className="diff-sign">
                        {line.kind === "added" ? "+" : line.kind === "removed" ? "-" : " "}
                      </span>
                      <span className="diff-code mono">
                        {renderDiffLineContent(line, searchText)}
                        {isFolded && foldEnd !== undefined && (
                          <button
                            type="button"
                            className="folded-inline-pill"
                            onClick={() => toggleFold(rawIdx)}
                          >
                            ⋯ {foldEnd - rawIdx} lines
                            {foldedHasChanges && <span className="folded-change-dot" />}
                          </button>
                        )}
                      </span>
                    </div>
                  );
                })}
              </div>
            ) : (
              <div className="diff-split-grid full-file-split-grid">
                {displayItems.map((item) => {
                  if (item.kind === "unchanged") {
                    return (
                      <button
                        key={item.id}
                        type="button"
                        className="unchanged-fold-bar"
                        onClick={() =>
                          setExpandedUnchangedIds((prev) => ({ ...prev, [item.id]: true }))
                        }
                      >
                        <span>
                          ⋯ {item.count} unchanged lines (lines {item.startLineNo}–{item.endLineNo})
                        </span>
                        <span style={{ color: "var(--accent-sky)", fontWeight: 600 }}>
                          Click to expand
                        </span>
                      </button>
                    );
                  }

                  const rawIdx = item.rawIdx;
                  const pair = flatSplitPairs[rawIdx];
                  const foldEnd = foldRegions[rawIdx];
                  const isFolded = Boolean(collapsedBlockStarts[rawIdx]);
                  let foldedHasChanges = false;
                  if (isFolded && foldEnd !== undefined) {
                    for (let r = rawIdx + 1; r <= Math.min(foldEnd, totalRawCount - 1); r++) {
                      if (isChangedRow(r)) {
                        foldedHasChanges = true;
                        break;
                      }
                    }
                  }
                  const isActiveMatch = activeSearchRawIdx === rawIdx;
                  return (
                    <div
                      key={`s-${rawIdx}`}
                      ref={(el) => {
                        lineRefs.current[rawIdx] = el;
                      }}
                      className={`diff-split-row full-file-split-row ${
                        isActiveMatch ? "diff-line-active-match" : ""
                      }`}
                    >
                      <div
                        className={`diff-split-cell full-file-split-cell ${
                          pair.left ? `diff-line-${pair.left.line.kind}` : "diff-line-empty"
                        }`}
                      >
                        <span
                          className={`diff-stripe diff-stripe-${
                            pair.left ? pair.left.line.kind : "context"
                          }`}
                        />
                        <span className="diff-lineno">{pair.left?.line.oldLineNo ?? ""}</span>
                        <span className="diff-code mono">
                          {pair.left ? renderDiffLineContent(pair.left.line, searchText) : ""}
                        </span>
                      </div>
                      <div
                        className={`diff-split-cell full-file-split-cell ${
                          pair.right ? `diff-line-${pair.right.line.kind}` : "diff-line-empty"
                        }`}
                      >
                        <span
                          className={`diff-stripe diff-stripe-${
                            pair.right ? pair.right.line.kind : "context"
                          }`}
                        />
                        <span className="diff-fold-gutter">
                          {foldEnd !== undefined ? (
                            <button
                              type="button"
                              className="fold-chevron-btn"
                              title={isFolded ? "Expand block" : "Collapse block"}
                              onClick={() => toggleFold(rawIdx)}
                            >
                              {isFolded ? <ChevronRight size={11} /> : <ChevronDown size={11} />}
                            </button>
                          ) : null}
                        </span>
                        <span className="diff-lineno">{pair.right?.line.newLineNo ?? ""}</span>
                        <span className="diff-code mono">
                          {pair.right ? renderDiffLineContent(pair.right.line, searchText) : ""}
                          {isFolded && foldEnd !== undefined && (
                            <button
                              type="button"
                              className="folded-inline-pill"
                              onClick={() => toggleFold(rawIdx)}
                            >
                              ⋯ {foldEnd - rawIdx} lines
                              {foldedHasChanges && <span className="folded-change-dot" />}
                            </button>
                          )}
                        </span>
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>

          {/* Right-edge overview ruler */}
          {!loading && diff && !diff.isBinary && totalRawCount > 0 && (
            <div
              className="overview-ruler"
              title="Click anywhere to jump in file"
              onClick={(e) => {
                const rect = e.currentTarget.getBoundingClientRect();
                const ratio = Math.min(Math.max(0, (e.clientY - rect.top) / Math.max(1, rect.height)), 1);
                const idx = Math.min(totalRawCount - 1, Math.floor(ratio * totalRawCount));
                revealAndScroll(idx, "smooth");
              }}
            >
              {Array.from({ length: totalRawCount }, (_, i) => {
                const isSearch = searchMatchSet.has(i);
                const changed = isChangedRow(i);
                if (!isSearch && !changed) return null;
                const kind =
                  localMode === "unified"
                    ? flatUnifiedLines[i].kind
                    : flatSplitPairs[i].right?.line.kind === "added"
                      ? "added"
                      : "removed";
                return (
                  <span
                    key={i}
                    className={`overview-tick ${
                      isSearch ? "tick-search" : kind === "added" ? "tick-add" : "tick-del"
                    }`}
                    style={{ top: `${(i / totalRawCount) * 100}%` }}
                  />
                );
              })}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
