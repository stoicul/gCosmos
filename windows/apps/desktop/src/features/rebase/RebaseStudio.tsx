import { useEffect, useState } from "react";
import { ArrowDown, ArrowUp, Play, RefreshCw, Sparkles, Wand2 } from "lucide-react";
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

  const loadPlan = async () => {
    try {
      const plan = await getRebasePlan(repoPath, ontoRef.trim() || "HEAD~5");
      setItems(plan);
    } catch (e) {
      onError(String(e));
    }
  };

  useEffect(() => {
    void loadPlan();
  }, [repoPath]);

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
            placeholder="HEAD~5 or main"
          />
          <button className="btn" onClick={() => void loadPlan()} disabled={loading}>
            <RefreshCw size={13} /> Load Stack
          </button>
          <button
            className="btn btn-primary"
            disabled={loading || items.length === 0}
            onClick={() => void onExecuteRebase(ontoRef.trim(), items)}
          >
            <Play size={13} /> Run Rebase
          </button>
        </div>

        <div style={{ flex: 1, overflowY: "auto", display: "flex", flexDirection: "column", gap: 6 }}>
          {items.length === 0 ? (
            <div className="muted-empty">
              No commits in range <span className="mono">{ontoRef}..HEAD</span>. Adjust Onto Base above.
            </div>
          ) : (
            items.map((item, idx) => (
              <div
                key={item.oid}
                className={`card rebase-card ${item.action === "drop" ? "rebase-dropped" : ""}`}
                draggable
                onDragStart={() => setDragIdx(idx)}
                onDragOver={(e) => e.preventDefault()}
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
                    <button className="btn-icon" onClick={() => moveItem(idx, idx - 1)} title="Move earlier">
                      <ArrowUp size={12} />
                    </button>
                    <button className="btn-icon" onClick={() => moveItem(idx, idx + 1)} title="Move later">
                      <ArrowDown size={12} />
                    </button>
                    <select
                      className="lane-select"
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
          <Sparkles size={13} color="#A855F7" />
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
              placeholder="Base branch (e.g. main)"
            />
            <button
              className="btn"
              disabled={loading}
              onClick={() => {
                void analyzeSmartAbsorb(repoPath, absorbBase.trim() || "main")
                  .then(setSuggestions)
                  .catch((e) => onError(String(e)));
              }}
            >
              <Wand2 size={13} /> Analyze Hunks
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
              Click Analyze Hunks to trace dirty edits to their originating branch commits.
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
                <div style={{ marginTop: 6, fontSize: 12, color: "#D8B4FE" }}>
                  ━━▶ Fixup target: <span className="mono badge badge-violet">{s.targetShortOid}</span> {s.targetSummary}
                </div>
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
