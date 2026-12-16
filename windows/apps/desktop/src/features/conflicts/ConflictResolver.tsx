import { useEffect, useMemo, useState } from "react";
import { AlertTriangle, Check, Play, Sparkles, XCircle } from "lucide-react";
import type { ActiveOperation, ConflictFileDetail } from "../../bridge/types";
import { getConflictFile } from "../../bridge/gcosmosBridge";

type BlockChoice = "ours" | "theirs" | "both-ot" | "both-to" | "custom";

export function ConflictResolver({
  repoPath,
  activeOperation,
  conflictedFiles,
  loading,
  onResolveFile,
  onContinueOp,
  onAbortOp,
  onError,
}: {
  repoPath: string;
  activeOperation: ActiveOperation;
  conflictedFiles: string[];
  loading: boolean;
  onResolveFile: (filePath: string, resolvedContent: string) => Promise<boolean>;
  onContinueOp: () => Promise<boolean>;
  onAbortOp: () => Promise<boolean>;
  onError: (msg: string) => void;
}) {
  const [selectedFile, setSelectedFile] = useState<string | null>(conflictedFiles[0] ?? null);
  const [detail, setDetail] = useState<ConflictFileDetail | null>(null);
  const [choices, setChoices] = useState<Record<string, BlockChoice>>({});
  const [customTexts, setCustomTexts] = useState<Record<string, string>>({});

  useEffect(() => {
    if (!selectedFile || !conflictedFiles.includes(selectedFile)) {
      setSelectedFile(conflictedFiles[0] ?? null);
    }
  }, [conflictedFiles, selectedFile]);

  useEffect(() => {
    if (!selectedFile) {
      setDetail(null);
      return;
    }
    let cancelled = false;
    getConflictFile(repoPath, selectedFile)
      .then((res) => {
        if (cancelled) return;
        setDetail(res.detail);
        const initChoices: Record<string, BlockChoice> = {};
        const initCustom: Record<string, string> = {};
        for (const seg of res.detail.segments) {
          if (seg.kind === "conflict") {
            initChoices[seg.id] = seg.trivialSuggestion ? "ours" : "ours";
            initCustom[seg.id] = seg.trivialSuggestion ?? seg.oursLines;
          }
        }
        setChoices(initChoices);
        setCustomTexts(initCustom);
      })
      .catch((e) => onError(String(e)));
    return () => {
      cancelled = true;
    };
  }, [repoPath, selectedFile, onError]);

  const resolvedPreview = useMemo(() => {
    if (!detail) return "";
    return detail.segments
      .map((seg) => {
        if (seg.kind === "clean") return seg.text;
        const choice = choices[seg.id] ?? "ours";
        if (choice === "ours") return seg.oursLines;
        if (choice === "theirs") return seg.theirsLines;
        if (choice === "both-ot") return `${seg.oursLines}\n${seg.theirsLines}`;
        if (choice === "both-to") return `${seg.theirsLines}\n${seg.oursLines}`;
        return customTexts[seg.id] ?? seg.oursLines;
      })
      .join("\n");
  }, [choices, customTexts, detail]);

  return (
    <div className="staging-workbench">
      {/* Conflict Manifest Rail */}
      <div className="staging-left">
        <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
          <div className="section-header" style={{ marginBottom: 0 }}>
            <span>Operation State</span>
            <span className={`badge ${activeOperation === "none" ? "badge-emerald" : "badge-coral"}`}>
              {activeOperation === "none" ? "Clean" : `${activeOperation} in progress`}
            </span>
          </div>

          {activeOperation !== "none" && (
            <div style={{ display: "flex", gap: 6 }}>
              <button
                className="btn btn-primary"
                style={{ flex: 1, justifyContent: "center" }}
                disabled={loading || conflictedFiles.length > 0}
                onClick={() => void onContinueOp()}
              >
                <Play size={13} /> Continue {activeOperation}
              </button>
              <button
                className="btn"
                disabled={loading}
                onClick={() => void onAbortOp()}
              >
                <XCircle size={13} color="#F43F5E" /> Abort
              </button>
            </div>
          )}
        </div>

        <div className="staging-section" style={{ maxHeight: "none", flex: 1 }}>
          <div className="section-header">
            <span>Conflicted Files ({conflictedFiles.length})</span>
          </div>
          <div className="staging-file-list">
            {conflictedFiles.length === 0 ? (
              <div className="muted-empty">
                {activeOperation === "none"
                  ? "No merge or rebase conflicts detected."
                  : "All conflicts resolved! Click Continue above to finish."}
              </div>
            ) : (
              conflictedFiles.map((fp) => (
                <div
                  key={fp}
                  className={`list-item ${selectedFile === fp ? "active" : ""}`}
                  onClick={() => setSelectedFile(fp)}
                >
                  <span className="mono file-label" style={{ display: "flex", alignItems: "center", gap: 6 }}>
                    <AlertTriangle size={12} color="#F43F5E" />
                    {fp}
                  </span>
                  <span className="badge badge-rose">U</span>
                </div>
              ))
            )}
          </div>
        </div>
      </div>

      {/* Block-Lego 3-Way Canvas */}
      <div className="staging-diff-pane" style={{ padding: 12, gap: 10, overflowY: "auto" }}>
        {!detail ? (
          <div className="diff-empty">
            Select a conflicted file from the left manifest to resolve conflicts with 3-way Lego blocks and blame context.
          </div>
        ) : (
          <>
            <div className="card" style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 10, flexWrap: "wrap" }}>
              <div>
                <div className="mono" style={{ fontWeight: 700, fontSize: 13 }}>{detail.path}</div>
                <div style={{ display: "flex", gap: 8, marginTop: 6, flexWrap: "wrap" }}>
                  {detail.oursBlame && (
                    <span className="badge badge-coral">
                      Ours ({detail.oursBlame.shortOid}): {detail.oursBlame.author} · "{detail.oursBlame.summary}" ({detail.oursBlame.relativeTime})
                    </span>
                  )}
                  {detail.theirsBlame && (
                    <span className="badge badge-violet">
                      Theirs ({detail.theirsBlame.shortOid}): {detail.theirsBlame.author} · "{detail.theirsBlame.summary}" ({detail.theirsBlame.relativeTime})
                    </span>
                  )}
                </div>
              </div>

              <button
                className="btn btn-primary"
                disabled={loading}
                onClick={() => void onResolveFile(detail.path, resolvedPreview)}
              >
                <Check size={14} /> Save & Mark Resolved
              </button>
            </div>

            {detail.segments.map((seg, idx) => {
              if (seg.kind === "clean") {
                return (
                  <pre key={`clean-${idx}`} className="conflict-clean mono">
                    {seg.text}
                  </pre>
                );
              }
              const activeChoice = choices[seg.id] ?? "ours";
              return (
                <div key={seg.id} className="conflict-card">
                  <div className="conflict-card-header">
                    <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                      <strong>Conflict Block @ line {seg.startLine}</strong>
                      {seg.trivialSuggestion && (
                        <span className="badge badge-emerald">
                          <Sparkles size={11} /> Whitespace-only trivial conflict
                        </span>
                      )}
                    </div>
                    <div style={{ display: "flex", gap: 4, flexWrap: "wrap" }}>
                      {(
                        [
                          ["ours", "Keep Ours"],
                          ["theirs", "Keep Theirs"],
                          ["both-ot", "Ours → Theirs"],
                          ["both-to", "Theirs → Ours"],
                          ["custom", "Custom Edit"],
                        ] as [BlockChoice, string][]
                      ).map(([mode, label]) => (
                        <button
                          key={mode}
                          className={`btn ${activeChoice === mode ? "btn-primary" : ""}`}
                          style={{ padding: "3px 8px", fontSize: 11 }}
                          onClick={() =>
                            setChoices((prev) => ({ ...prev, [seg.id]: mode }))
                          }
                        >
                          {label}
                        </button>
                      ))}
                    </div>
                  </div>

                  <div className={`conflict-columns ${seg.baseLines !== null ? "three-col" : "two-col"}`}>
                    <div className="conflict-col conflict-ours">
                      <div className="conflict-col-title">Ours ({seg.oursLabel || "HEAD"})</div>
                      <pre className="mono">{seg.oursLines}</pre>
                    </div>
                    {seg.baseLines !== null && (
                      <div className="conflict-col conflict-base">
                        <div className="conflict-col-title">Base (Ancestor)</div>
                        <pre className="mono">{seg.baseLines}</pre>
                      </div>
                    )}
                    <div className="conflict-col conflict-theirs">
                      <div className="conflict-col-title">Theirs ({seg.theirsLabel || "Incoming"})</div>
                      <pre className="mono">{seg.theirsLines}</pre>
                    </div>
                  </div>

                  {activeChoice === "custom" && (
                    <textarea
                      className="repo-input mono"
                      rows={4}
                      value={customTexts[seg.id] ?? ""}
                      onChange={(e) =>
                        setCustomTexts((prev) => ({ ...prev, [seg.id]: e.target.value }))
                      }
                    />
                  )}
                </div>
              );
            })}
          </>
        )}
      </div>
    </div>
  );
}
