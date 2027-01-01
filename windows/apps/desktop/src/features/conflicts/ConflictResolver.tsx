import { useEffect, useMemo, useState } from "react";
import { AlertTriangle, Check, Play, Sparkles, XCircle } from "lucide-react";
import type { ActiveOperation, ConflictFileDetail } from "../../bridge/types";
import { getConflictFile } from "../../bridge/gcosmosBridge";
import { clickable } from "../../components/a11y";
import { confirmAction } from "../../components/ConfirmDialog";
import { buildResolvedText, type BlockChoice } from "./resolveText";

const OPERATION_LABEL: Record<ActiveOperation, string> = {
  none: "None",
  merge: "merge",
  rebase: "rebase",
  cherryPick: "cherry-pick",
  revert: "revert",
};

const CHOICES: [BlockChoice, string][] = [
  ["ours", "Keep Ours"],
  ["theirs", "Keep Theirs"],
  ["both-ot", "Ours, then Theirs"],
  ["both-to", "Theirs, then Ours"],
  ["custom", "Custom Edit"],
];

export function ConflictResolver({
  repoPath,
  activeOperation,
  conflictedFiles,
  loading,
  onResolveFile,
  onResolveWithSide,
  onContinueOp,
  onAbortOp,
  onError,
}: {
  repoPath: string;
  activeOperation: ActiveOperation;
  conflictedFiles: string[];
  loading: boolean;
  onResolveFile: (filePath: string, resolvedContent: string) => Promise<boolean>;
  onResolveWithSide: (filePath: string, useTheirs: boolean) => Promise<boolean>;
  onContinueOp: () => Promise<boolean>;
  onAbortOp: () => Promise<boolean>;
  onError: (msg: string) => void;
}) {
  const [selectedFile, setSelectedFile] = useState<string | null>(conflictedFiles[0] ?? null);
  const [detail, setDetail] = useState<ConflictFileDetail | null>(null);
  const [choices, setChoices] = useState<Record<string, BlockChoice | undefined>>({});
  const [customTexts, setCustomTexts] = useState<Record<string, string>>({});

  useEffect(() => {
    if (!selectedFile || !conflictedFiles.includes(selectedFile)) {
      setSelectedFile(conflictedFiles[0] ?? null);
    }
  }, [conflictedFiles, selectedFile]);

  useEffect(() => {
    setDetail(null);
    if (!selectedFile) return;
    let cancelled = false;
    getConflictFile(repoPath, selectedFile)
      .then((res) => {
        if (cancelled) return;
        const initChoices: Record<string, BlockChoice | undefined> = {};
        const initCustom: Record<string, string> = {};
        for (const seg of res.detail.segments) {
          if (seg.kind === "conflict") {
            // Only blocks that differ in whitespace alone are decided in advance.
            initChoices[seg.id] = seg.trivialSuggestion !== null ? "ours" : undefined;
            initCustom[seg.id] = seg.oursEmpty ? seg.theirsLines : seg.oursLines;
          }
        }
        setChoices(initChoices);
        setCustomTexts(initCustom);
        setDetail(res.detail);
      })
      .catch((e) => {
        if (!cancelled) onError(String(e));
      });
    return () => {
      cancelled = true;
    };
  }, [repoPath, selectedFile, onError]);

  const resolved = useMemo(
    () => (detail ? buildResolvedText(detail, choices, customTexts) : { text: "", undecided: 0 }),
    [choices, customTexts, detail]
  );
  const totalBlocks = detail?.segments.filter((s) => s.kind === "conflict").length ?? 0;

  const chooseRemaining = (side: "ours" | "theirs") => {
    if (!detail) return;
    setChoices((prev) => {
      const next = { ...prev };
      for (const seg of detail.segments) {
        if (seg.kind === "conflict" && !next[seg.id]) next[seg.id] = side;
      }
      return next;
    });
  };

  const abort = async () => {
    const label = OPERATION_LABEL[activeOperation];
    const ok = await confirmAction({
      title: `Abort this ${label}?`,
      message: `Every conflict you resolved during this ${label} is thrown away and the branch goes back to where it was before.`,
      confirmLabel: `Abort ${label}`,
      danger: true,
    });
    if (ok) await onAbortOp();
  };

  return (
    <div className="staging-workbench">
      <div className="staging-left">
        <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
          <div className="section-header" style={{ marginBottom: 0 }}>
            <span>Operation State</span>
            <span className={`badge ${activeOperation === "none" ? "badge-emerald" : "badge-coral"}`}>
              {activeOperation === "none"
                ? "Clean"
                : `${OPERATION_LABEL[activeOperation]} in progress`}
            </span>
          </div>

          {activeOperation !== "none" && (
            <>
              <div style={{ display: "flex", gap: 6 }}>
                <button
                  className="btn btn-primary"
                  style={{ flex: 1, justifyContent: "center" }}
                  disabled={loading || conflictedFiles.length > 0}
                  title={
                    conflictedFiles.length > 0
                      ? `Resolve ${conflictedFiles.length} more file(s) first`
                      : undefined
                  }
                  onClick={() => void onContinueOp()}
                >
                  <Play size={13} /> Continue {OPERATION_LABEL[activeOperation]}
                </button>
                <button className="btn" disabled={loading} onClick={() => void abort()}>
                  <XCircle size={13} color="var(--accent-rose)" /> Abort
                </button>
              </div>
              {activeOperation === "rebase" && (
                <div className="hint-text">
                  During a rebase, "ours" is the branch you are rebasing onto and "theirs" is your
                  own commit.
                </div>
              )}
            </>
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
                  : "All conflicts are resolved. Click Continue above to finish."}
              </div>
            ) : (
              conflictedFiles.map((fp) => (
                <div
                  key={fp}
                  className={`list-item ${selectedFile === fp ? "active" : ""}`}
                  title={fp}
                  {...clickable(() => setSelectedFile(fp))}
                >
                  <span className="mono file-label">
                    <AlertTriangle
                      size={12}
                      color="var(--accent-rose)"
                      style={{ marginRight: 6, verticalAlign: "-2px" }}
                    />
                    {fp}
                  </span>
                </div>
              ))
            )}
          </div>
        </div>
      </div>

      <div className="staging-diff-pane" style={{ padding: 12, gap: 10, overflowY: "auto" }}>
        {!detail ? (
          <div className="diff-empty">
            {selectedFile
              ? "Loading conflict..."
              : conflictedFiles.length === 0
                ? "Nothing to resolve. When a merge, rebase, cherry-pick or revert runs into conflicts, the files appear here."
                : "Select a conflicted file on the left."}
          </div>
        ) : (
          <>
            <div className="card conflict-file-header">
              <div style={{ minWidth: 0 }}>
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

              {detail.textResolvable && (
                <div style={{ display: "flex", alignItems: "center", gap: 6, flexWrap: "wrap" }}>
                  <span className={`badge ${resolved.undecided > 0 ? "badge-amber" : "badge-emerald"}`}>
                    {totalBlocks - resolved.undecided} of {totalBlocks} decided
                  </span>
                  {resolved.undecided > 1 && (
                    <>
                      <button className="btn btn-sm" onClick={() => chooseRemaining("ours")}>
                        Rest: Ours
                      </button>
                      <button className="btn btn-sm" onClick={() => chooseRemaining("theirs")}>
                        Rest: Theirs
                      </button>
                    </>
                  )}
                  <button
                    className="btn btn-primary"
                    disabled={loading || resolved.undecided > 0}
                    title={
                      resolved.undecided > 0
                        ? `Choose a version for ${resolved.undecided} more block(s)`
                        : undefined
                    }
                    onClick={() => void onResolveFile(detail.path, resolved.text)}
                  >
                    <Check size={14} /> Save & Mark Resolved
                  </button>
                </div>
              )}
            </div>

            {!detail.textResolvable && (
              <div className="card" style={{ display: "flex", flexDirection: "column", gap: 10 }}>
                <div>
                  {detail.oursExists && detail.theirsExists
                    ? "This file can't be merged block by block, for example because it is binary. Choose which whole version to keep."
                    : `${detail.oursExists ? "Theirs" : "Ours"} deleted this file while the other side changed it. Choose whether to keep it.`}
                </div>
                <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
                  <button
                    className="btn"
                    disabled={loading}
                    onClick={() => void onResolveWithSide(detail.path, false)}
                  >
                    {detail.oursExists ? "Keep our version" : "Delete the file (ours)"}
                  </button>
                  <button
                    className="btn"
                    disabled={loading}
                    onClick={() => void onResolveWithSide(detail.path, true)}
                  >
                    {detail.theirsExists ? "Keep their version" : "Delete the file (theirs)"}
                  </button>
                </div>
              </div>
            )}

            {detail.textResolvable &&
              detail.segments.map((seg, idx) => {
                if (seg.kind === "clean") {
                  return (
                    <pre key={`clean-${idx}`} className="conflict-clean mono">
                      {seg.text}
                    </pre>
                  );
                }
                const activeChoice = choices[seg.id];
                return (
                  <div
                    key={seg.id}
                    className={`conflict-card ${activeChoice ? "decided" : ""}`}
                  >
                    <div className="conflict-card-header">
                      <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                        <strong>Conflict at line {seg.startLine}</strong>
                        {seg.trivialSuggestion !== null && (
                          <span className="badge badge-emerald">
                            <Sparkles size={11} /> Only whitespace differs
                          </span>
                        )}
                      </div>
                      <div style={{ display: "flex", gap: 4, flexWrap: "wrap" }}>
                        {CHOICES.map(([mode, label]) => (
                          <button
                            key={mode}
                            className={`btn btn-sm ${activeChoice === mode ? "btn-primary" : ""}`}
                            aria-pressed={activeChoice === mode}
                            onClick={() => setChoices((prev) => ({ ...prev, [seg.id]: mode }))}
                          >
                            {label}
                          </button>
                        ))}
                      </div>
                    </div>

                    <div className={`conflict-columns ${seg.baseLines !== null ? "three-col" : "two-col"}`}>
                      <div className="conflict-col conflict-ours">
                        <div className="conflict-col-title">Ours ({seg.oursLabel || "HEAD"})</div>
                        <pre className="mono">{seg.oursEmpty ? <em>Block deleted</em> : seg.oursLines}</pre>
                      </div>
                      {seg.baseLines !== null && (
                        <div className="conflict-col conflict-base">
                          <div className="conflict-col-title">Base (common ancestor)</div>
                          <pre className="mono">{seg.baseLines}</pre>
                        </div>
                      )}
                      <div className="conflict-col conflict-theirs">
                        <div className="conflict-col-title">Theirs ({seg.theirsLabel || "Incoming"})</div>
                        <pre className="mono">{seg.theirsEmpty ? <em>Block deleted</em> : seg.theirsLines}</pre>
                      </div>
                    </div>

                    {activeChoice === "custom" && (
                      <textarea
                        className="repo-input mono"
                        rows={Math.min(16, Math.max(4, (customTexts[seg.id] ?? "").split("\n").length + 1))}
                        style={{ resize: "vertical" }}
                        aria-label={`Custom text for the conflict at line ${seg.startLine}`}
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
