import { useState } from "react";
import { History, Plus, RotateCcw, X } from "lucide-react";
import type { SnapshotEntry } from "../../bridge/types";

export function TimeMachineModal({
  snapshots,
  loading,
  onClose,
  onCapture,
  onRestore,
}: {
  snapshots: SnapshotEntry[];
  loading: boolean;
  onClose: () => void;
  onCapture: (label: string) => Promise<void>;
  onRestore: (snapshotId: string) => Promise<void>;
}) {
  const [label, setLabel] = useState("");

  const createCheckpoint = async () => {
    const clean = label.trim() || "Manual safety checkpoint";
    await onCapture(clean);
    setLabel("");
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-card" onClick={(e) => e.stopPropagation()}>
        <div className="topbar" style={{ borderBottom: "1px solid var(--border-subtle)" }}>
          <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <History size={16} color="#FB923C" />
            <strong>Visual Time Machine</strong>
            <span className="badge badge-violet">{snapshots.length} snapshots</span>
          </div>
          <button className="btn" onClick={onClose} aria-label="Close Time Machine" title="Close Time Machine">
            <X size={14} />
          </button>
        </div>

        <div className="modal-body">
          <div className="card" style={{ display: "flex", gap: 8, alignItems: "center" }}>
            <input
              className="repo-input"
              placeholder="Checkpoint label (e.g. Before refactor)..."
              value={label}
              onChange={(e) => setLabel(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  void createCheckpoint();
                }
              }}
            />
            <button
              className="btn btn-primary"
              disabled={loading}
              onClick={() => void createCheckpoint()}
            >
              <Plus size={14} />
              Save Checkpoint
            </button>
          </div>

          <div style={{ fontSize: 12, color: "var(--text-secondary)" }}>
            gCosmos automatically captures a Git-native snapshot (HEAD + Index + Working Tree, including untracked files) before destructive or history-changing operations.
          </div>

          {snapshots.length === 0 ? (
            <div className="card" style={{ color: "var(--text-muted)" }}>
              No snapshots recorded yet in this repository. Save a manual checkpoint or run any commit, merge, or discard action.
            </div>
          ) : (
            snapshots.map((snap, idx) => (
              <div
                key={snap.id}
                className="card"
                style={{
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "space-between",
                  gap: 12,
                }}
              >
                <div style={{ minWidth: 0 }}>
                  <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                    <span className={`badge ${idx === 0 ? "badge-coral" : ""}`}>
                      {idx === 0 ? "Latest" : `#${snapshots.length - idx}`}
                    </span>
                    <strong>{snap.actionLabel}</strong>
                  </div>
                  <div style={{ display: "flex", gap: 10, marginTop: 5, fontSize: 11, color: "var(--text-secondary)", flexWrap: "wrap" }}>
                    <span>
                      Branch: <strong className="mono">{snap.headRef ?? "detached"}</strong>
                    </span>
                    {snap.headOid && (
                      <span className="mono" style={{ color: "var(--accent-coral)" }}>
                        {snap.headOid.slice(0, 7)}
                      </span>
                    )}
                    <span>{snap.dirtyCount} uncommitted item(s)</span>
                    <span style={{ color: "var(--text-muted)" }}>
                      {new Date(snap.timestampUtc).toLocaleString()}
                    </span>
                  </div>
                </div>

                <button
                  className="btn"
                  disabled={loading}
                  onClick={() => void onRestore(snap.id)}
                  title="Restore HEAD and working tree files to this snapshot"
                >
                  <RotateCcw size={13} />
                  Restore State
                </button>
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
