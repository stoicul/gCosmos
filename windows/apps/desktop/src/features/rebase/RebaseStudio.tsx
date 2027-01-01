import { useEffect, useRef, useState } from "react";
import { ArrowDown, ArrowUp, Play, RefreshCw, Sparkles, Wand2 } from "lucide-react";
import { confirmAction } from "../../components/ConfirmDialog";
import type { AbsorbSuggestion, RebaseAction, RebasePlanItem } from "../../bridge/types";
import { analyzeSmartAbsorb, getRebasePlan } from "../../bridge/gcosmosBridge";

const ACTIONS: { value: RebaseAction; label: string; badge: string }[] = [
  { value: "pick", label: "Pick", badge: "badge-emerald" },
  { value: "reword", label: "Reword", badge: "badge-coral" },
  { value: "squash", label: "Squash", badge: "badge-violet" },
  { value: "fixup", label: "Fixup", badge: "badge-violet" },
  { value: "drop", label: "Drop", badge: "badge-rose" },
];

export function RebaseStudio({
  repoPath,
  loading,
  onExecuteRebase,
  onApplyAbsorb,
  onError,
}: {
  repoPath: string;
  loading: boolean;
  onExecuteRebase: (ontoRef: string, items: RebasePlanItem[]) => Promise<boolean>;
  onApplyAbsorb: (suggestions: AbsorbSuggestion[]) => Promise<boolean>;
  onError: (msg: string) => void;
}) {
  const [ontoRef, setOntoRef] = useState("HEAD~5");
  const [items, setItems] = useState<RebasePlanItem[]>([]);
  const [dragIdx, setDragIdx] = useState<number | null>(null);
  const [absorbBase, setAbsorbBase] = useState("main");
  const [suggestions, setSuggestions] = useState<AbsorbSuggestion[]>([]);

  const [loadedBase, setLoadedBase] = useState<string | null>(null);
  const [planLoading, setPlanLoading] = useState(false);
  const [analyzed, setAnalyzed] = useState(false);
  const [analyzing, setAnalyzing] = useState(false);
  const requestRef = useRef(0);

  const loadPlan = async (base: string, quiet = false) => {
    const request = ++requestRef.current;
    setPlanLoading(true);
    try {
      const plan = await getRebasePlan(repoPath, base);
      if (request !== requestRef.current) return;
      setItems(plan);
      setLoadedBase(base);
    } catch (e) {
      if (request !== requestRef.current) return;
      setItems([]);
      setLoadedBase(null);
      // HEAD~5 does not exist in a short history. That is no reason to greet the user with an error.
      if (!quiet) onError(String(e));
    } finally {
      if (request === requestRef.current) setPlanLoading(false);
    }
  };

  useEffect(() => {
    setSuggestions([]);
    setAnalyzed(false);
    setOntoRef("HEAD~5");
    void loadPlan("HEAD~5", true);
  }, [repoPath]);

  const base = ontoRef.trim();
  const planIsCurrent = loadedBase !== null && loadedBase === base;
  const droppedCount = items.filter((i) => i.action === "drop").length;
  const firstKept = items.find((i) => i.action !== "drop");
  const planProblem =
    items.length === 0
      ? null
      : !firstKept
        ? "Every commit is dropped. Keep at least one."
        : firstKept.action === "squash" || firstKept.action === "fixup"
          ? "The first kept commit has nothing before it to be combined with. Set it to Pick or Reword."
          : null;

  const run = async () => {
    const ok = await confirmAction({
      title: "Rewrite these commits?",
      message: `${items.length} commits become ${resultingCount}${
        droppedCount > 0 ? `, and ${droppedCount} dropped commit(s) disappear from the branch` : ""
      }. The commits get new ids, so a branch that is already pushed needs a force push afterwards. A snapshot is saved first.`,
      confirmLabel: "Run rebase",
      danger: true,
    });
    if (ok && (await onExecuteRebase(base, items))) await loadPlan(base, true);
  };

  const moveItem = (from: number, to: number) => {
    if (to < 0 || to >= items.length || from === to) return;
    setItems((prev) => {
      const next = [...prev];
      const [moved] = next.splice(from, 1);
      next.splice(to, 0, moved);
      return next;
    });
  };

  const resultingCount = items.filter(
    (i) => i.action === "pick" || i.action === "reword"
  ).length;

  return (
    <div className="staging-workbench" style={{ gridTemplateColumns: "1.2fr 1fr" }}>
      {/* Visual Rebase Storyboard */}
      <div className="staging-left" style={{ borderRight: "1px solid var(--border-subtle)" }}>
        <div className="section-header">
          <span>Visual Rebase Storyboard</span>
          <span className="badge badge-violet">
            {items.length} → {resultingCount} commits
          </span>
        </div>

        <div className="card" style={{ display: "flex", gap: 6, alignItems: "center" }}>
          <span style={{ fontSize: 11, color: "var(--text-muted)" }}>Onto Base:</span>
          <input
            className="repo-input"
            style={{ flex: 1 }}
            value={ontoRef}
            onChange={(e) => setOntoRef(e.target.value)}
            aria-label="Base commit or branch"
            placeholder="HEAD~5 or main"
            onKeyDown={(e) => {
              if (e.key === "Enter" && base) void loadPlan(base);
            }}
          />
          <button className="btn" onClick={() => void loadPlan(base || "HEAD~5")} disabled={loading || planLoading || !base}>
            <RefreshCw size={13} className={planLoading ? "spin" : undefined} /> Load Stack
          </button>
          <button
            className="btn btn-primary"
            disabled={loading || planLoading || items.length === 0 || !planIsCurrent || planProblem !== null}
            title={!planIsCurrent ? "Load the stack for this base first" : (planProblem ?? undefined)}
            onClick={() => void run()}
          >
            <Play size={13} /> Run Rebase
          </button>
        </div>

        {items.length > 0 && !planIsCurrent && (
          <div className="hint-text">
            The list below belongs to <span className="mono">{loadedBase}</span>. Load the stack
            again to use the new base.
          </div>
        )}
        {planIsCurrent && planProblem && <div className="hint-text warn">{planProblem}</div>}

        <div style={{ flex: 1, overflowY: "auto", display: "flex", flexDirection: "column", gap: 6 }}>
          {items.length === 0 ? (
            <div className="muted-empty">
              {planLoading
                ? "Loading commits..."
                : loadedBase === null
                  ? "Enter the commit or branch your work starts from, for example main, then click Load Stack."
                  : `There are no commits after ${loadedBase}. Choose an earlier base above.`}
            </div>
          ) : (
            items.map((item, idx) => (
              <div
                key={item.oid}
                className={`card rebase-card ${item.action === "drop" ? "rebase-dropped" : ""}`}
                draggable
                onDragStart={() => setDragIdx(idx)}
                onDragOver={(e) => e.preventDefault()}
                onDragEnd={() => setDragIdx(null)}
                onDrop={() => {
                  if (dragIdx !== null) moveItem(dragIdx, idx);
                  setDragIdx(null);
                }}
              >
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8 }}>
                  <div style={{ display: "flex", alignItems: "center", gap: 8, minWidth: 0 }}>
                    <span className="mono badge">{item.shortOid}</span>
                    <strong style={{ overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                      {item.summary}
                    </strong>
                  </div>

                  <div style={{ display: "flex", alignItems: "center", gap: 4, flexShrink: 0 }}>
                    <button className="btn-icon" disabled={idx === 0} onClick={() => moveItem(idx, idx - 1)} title="Move earlier" aria-label="Move earlier">
                      <ArrowUp size={12} />
                    </button>
                    <button className="btn-icon" disabled={idx === items.length - 1} onClick={() => moveItem(idx, idx + 1)} title="Move later" aria-label="Move later">
                      <ArrowDown size={12} />
                    </button>
                    <select
                      className="lane-select"
                      aria-label={`Action for ${item.shortOid}`}
                      value={item.action}
                      onChange={(e) => {
                        const action = e.target.value as RebaseAction;
                        setItems((prev) =>
                          prev.map((it, i) =>
                            i === idx
                              ? {
                                  ...it,
                                  action,
                                  newMessage:
                                    action === "reword" && !it.newMessage
                                      ? it.summary
                                      : it.newMessage,
                                }
                              : it
                          )
                        );
                      }}
                    >
                      {ACTIONS.map((a) => (
                        <option key={a.value} value={a.value}>
                          {a.label}
                        </option>
                      ))}
                    </select>
                  </div>
                </div>

                {(item.action === "reword" || item.action === "squash") && (
                  <input
                    className="repo-input"
                    style={{ marginTop: 6, fontSize: 11 }}
                    value={item.newMessage ?? item.summary}
                    placeholder="New commit message..."
                    onChange={(e) => {
                      const val = e.target.value;
                      setItems((prev) =>
                        prev.map((it, i) => (i === idx ? { ...it, newMessage: val } : it))
                      );
                    }}
                  />
                )}
              </div>
            ))
          )}
        </div>
      </div>

      {/* Visual Smart Hunk Absorb */}
      <div className="staging-diff-pane" style={{ padding: 12, gap: 10 }}>
        <div className="section-header" style={{ marginBottom: 0 }}>
          <span>Visual Smart Hunk Absorb</span>
          <Sparkles size={13} color="var(--accent-violet)" />
        </div>

        <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
          <div style={{ fontSize: 12, color: "var(--text-secondary)" }}>
            Traces unstaged modified hunks via <span className="mono">git blame</span> back to ancestor commits in your stack and creates targeted <span className="mono">fixup!</span> commits in 1 click.
          </div>
          <div style={{ display: "flex", gap: 6 }}>
            <input
              className="repo-input"
              value={absorbBase}
              onChange={(e) => setAbsorbBase(e.target.value)}
              aria-label="Base branch for absorb"
              placeholder="Base branch (e.g. main)"
            />
            <button
              className="btn"
              disabled={loading || analyzing}
              onClick={() => {
                setAnalyzing(true);
                void analyzeSmartAbsorb(repoPath, absorbBase.trim() || "main")
                  .then((found) => {
                    setSuggestions(found);
                    setAnalyzed(true);
                  })
                  .catch((e) => onError(String(e)))
                  .finally(() => setAnalyzing(false));
              }}
            >
              <Wand2 size={13} /> {analyzing ? "Analyzing..." : "Analyze Hunks"}
            </button>
            <button
              className="btn btn-primary"
              disabled={loading || suggestions.length === 0}
              onClick={() =>
                void onApplyAbsorb(suggestions).then((ok) => {
                  if (ok) setSuggestions([]);
                })
              }
            >
              Apply ({suggestions.length})
            </button>
          </div>
        </div>

        <div style={{ flex: 1, overflowY: "auto", display: "flex", flexDirection: "column", gap: 8 }}>
          {suggestions.length === 0 ? (
            <div className="muted-empty">
              {analyzed
                ? "No matching commits found. Your unstaged edits don't touch lines from commits after this base."
                : "Click Analyze Hunks to match your unstaged edits with the commits they belong to."}
            </div>
          ) : (
            suggestions.map((s) => (
              <div key={`${s.filePath}-${s.hunkIndex}`} className="card" style={{ borderLeft: "3px solid #A855F7" }}>
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8 }}>
                  <span className="mono" style={{ fontSize: 12, color: "var(--accent-coral)" }}>
                    {s.filePath}
                  </span>
                  <span className="mono badge">{s.hunkHeader}</span>
                </div>
                <div style={{ marginTop: 6, fontSize: 12, color: "var(--violet-text)" }}>
                  Goes into: <span className="mono badge badge-violet">{s.targetShortOid}</span> {s.targetSummary}
                </div>
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
