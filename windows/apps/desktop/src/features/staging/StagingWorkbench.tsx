import { useState } from "react";
import { Check, Minus, Plus, RotateCcw, Send, Shield, Trash2 } from "lucide-react";
import type { FileDiff, ImageDiffData, StagingLane, WorkingTreeFile } from "../../bridge/types";
import type { DiffViewMode } from "../../stores/appStore";
import { clickable } from "../../components/a11y";
import { confirmAction } from "../../components/ConfirmDialog";
import { DiffViewer } from "../diff/DiffViewer";
import { ImageDiffViewer } from "../diff/ImageDiffViewer";

const CONVENTIONAL_PREFIXES = ["feat:", "fix:", "refactor:", "docs:", "chore:"];
const STATUS_BADGE: Record<string, [string, string]> = {
  added: ["A", "badge-emerald"],
  untracked: ["U", "badge-emerald"],
  deleted: ["D", "badge-rose"],
  renamed: ["R", "badge-violet"],
  conflicted: ["!", "badge-rose"],
};

function StatusBadge({ status }: { status: string }) {
  const [letter, cls] = STATUS_BADGE[status] ?? ["M", "badge-coral"];
  return (
    <span className={`badge ${cls}`} title={status} aria-label={status}>
      {letter}
    </span>
  );
}

const BUCKET_COLORS = ["#FB923C", "#A855F7", "#38BDF8", "#34D399"];

export function StagingWorkbench({
  workingTree,
  lanes,
  selectedFile,
  activeDiff,
  activeImage,
  diffViewMode,
  zenDiff,
  loading,
  onSelectFile,
  onStageFile,
  onUnstageFile,
  onStageAllSafe,
  onUnstageAll,
  onDiscardFile,
  onStageHunk,
  onStageLines,
  onCommit,
  onAssignFileToLane,
  onUpsertLane,
  onDeleteLane,
  onCommitLane,
  onModeChange,
  onToggleZen,
}: {
  workingTree: WorkingTreeFile[];
  lanes: StagingLane[];
  selectedFile: WorkingTreeFile | null;
  activeDiff: FileDiff | null;
  activeImage: ImageDiffData | null;
  diffViewMode: DiffViewMode;
  zenDiff: boolean;
  loading: boolean;
  onSelectFile: (file: WorkingTreeFile) => void;
  onStageFile: (path: string) => void;
  onUnstageFile: (path: string) => void;
  onStageAllSafe: () => void;
  onUnstageAll: () => void;
  onDiscardFile: (file: WorkingTreeFile) => void;
  onStageHunk: (hunkIndex: number) => void;
  onStageLines: (hunkIndex: number, lineIndices: number[]) => void;
  onCommit: (summary: string, body: string, amend: boolean) => Promise<boolean>;
  onAssignFileToLane: (laneId: string | null, filePath: string) => Promise<void>;
  onUpsertLane: (lane: StagingLane) => Promise<void>;
  onDeleteLane: (laneId: string) => Promise<void>;
  onCommitLane: (laneId: string, summary: string) => Promise<boolean>;
  onModeChange: (mode: DiffViewMode) => void;
  onToggleZen: () => void;
}) {
  const [summary, setSummary] = useState("");
  const [body, setBody] = useState("");
  const [amend, setAmend] = useState(false);
  const [dragOverLaneId, setDragOverLaneId] = useState<string | null>(null);
  const [laneDrafts, setLaneDrafts] = useState<Record<string, string>>({});

  const unstaged = workingTree.filter((f) => !f.staged);
  const staged = workingTree.filter((f) => f.staged);

  const quarantineCount = lanes
    .filter((l) => l.kind === "quarantine")
    .reduce((acc, l) => acc + l.files.length, 0);

  const laneForFile = (path: string): StagingLane | undefined =>
    lanes.find((l) => l.files.includes(path));

  const canCommit = summary.trim().length > 0 && (staged.length > 0 || amend) && !loading;

  const submitCommit = async () => {
    if (!canCommit) return;
    const ok = await onCommit(summary.trim(), body.trim(), amend);
    if (ok) {
      setSummary("");
      setBody("");
      setAmend(false);
    }
  };

  const nextBucketName = () => {
    const used = new Set(lanes.map((l) => l.name));
    for (let i = 0; ; i++) {
      const name = `Bucket ${i < 26 ? String.fromCharCode(65 + i) : i + 1}`;
      if (!used.has(name)) return name;
    }
  };

  const discard = async (file: WorkingTreeFile) => {
    const isNew = file.status === "untracked";
    const ok = await confirmAction({
      title: isNew ? "Delete this new file?" : "Discard these changes?",
      message: `${file.path} ${
        isNew ? "is removed from your folder" : "goes back to its last staged or committed version"
      }. A snapshot is saved first, so you can get it back from Time Machine.`,
      confirmLabel: isNew ? "Delete file" : "Discard changes",
      danger: true,
    });
    if (ok) onDiscardFile(file);
  };

  const commitOnCtrlEnter = (e: React.KeyboardEvent) => {
    if ((e.ctrlKey || e.metaKey) && e.key === "Enter") {
      e.preventDefault();
      void submitCommit();
    }
  };

  const addBucket = () => {
    const bucketNum = lanes.filter((l) => l.kind === "bucket").length + 1;
    const id = `lane-${Date.now()}`;
    const color = BUCKET_COLORS[(bucketNum - 1) % BUCKET_COLORS.length];
    void onUpsertLane({
      id,
      name: nextBucketName(),
      kind: "bucket",
      color,
      draftSummary: "",
      draftBody: "",
      files: [],
    });
  };

  return (
    <div className={`staging-workbench ${zenDiff ? "zen-mode" : ""}`}>
      {!zenDiff && (
        <div className="staging-left">
          {/* Unstaged Changes (Draggable into Buckets & Quarantine) */}
          <div className="staging-section">
            <div className="section-header">
              <span>Unstaged Changes ({unstaged.length})</span>
              {unstaged.length > 0 && (
                <button
                  className="btn"
                  style={{ padding: "2px 7px", fontSize: 11 }}
                  onClick={onStageAllSafe}
                  disabled={loading}
                  title="Stages all unstaged files except those shielded in Keep Local (Quarantine)"
                >
                  <Plus size={12} /> Stage All{quarantineCount > 0 ? " (Safe)" : ""}
                </button>
              )}
            </div>
            <div className="staging-file-list">
              {unstaged.length === 0 ? (
                <div className="muted-empty">No unstaged files</div>
              ) : (
                unstaged.map((file) => {
                  const active =
                    selectedFile?.path === file.path && selectedFile?.staged === file.staged;
                  const assignedLane = laneForFile(file.path);
                  return (
                    <div
                      key={`u-${file.path}`}
                      className={`list-item ${active ? "active" : ""}`}
                      draggable
                      onDragStart={(e) => e.dataTransfer.setData("text/gcosmos-file", file.path)}
                      {...clickable(() => onSelectFile(file))}
                    >
                      <StatusBadge status={file.status} />
                      <span className="mono file-label" style={{ flex: 1 }} title={`${file.path} (drag to a Commit Bucket or Quarantine)`}>
                        {file.path}
                      </span>
                      <div style={{ display: "flex", alignItems: "center", gap: 4, flexShrink: 0 }}>
                        <select
                          className="lane-select"
                          value={assignedLane?.id ?? ""}
                          onClick={(e) => e.stopPropagation()}
                          onChange={(e) => {
                            const val = e.target.value || null;
                            void onAssignFileToLane(val, file.path);
                          }}
                          style={
                            assignedLane
                              ? { borderColor: assignedLane.color, color: "var(--text-primary)" }
                              : undefined
                          }
                          aria-label={`Lane for ${file.path}`}
                          title="Assign file to Commit Bucket or Quarantine"
                        >
                          <option value="">Lane...</option>
                          {lanes.map((l) => (
                            <option key={l.id} value={l.id}>
                              {l.name}
                            </option>
                          ))}
                        </select>
                        <button
                          className="btn-icon"
                          disabled={loading}
                          aria-label={`Stage ${file.path}`}
                          title="Stage file"
                          onClick={(e) => {
                            e.stopPropagation();
                            onStageFile(file.path);
                          }}
                        >
                          <Plus size={12} />
                        </button>
                        <button
                          className="btn-icon danger"
                          disabled={loading}
                          aria-label={`Discard changes in ${file.path}`}
                          title="Discard changes (a snapshot is saved in Time Machine)"
                          onClick={(e) => {
                            e.stopPropagation();
                            void discard(file);
                          }}
                        >
                          <RotateCcw size={12} />
                        </button>
                      </div>
                    </div>
                  );
                })
              )}
            </div>
          </div>

          {/* Staged Changes */}
          <div className="staging-section">
            <div className="section-header">
              <span>Staged Changes ({staged.length})</span>
              {staged.length > 0 && (
                <button
                  className="btn"
                  style={{ padding: "2px 7px", fontSize: 11 }}
                  onClick={onUnstageAll}
                  disabled={loading}
                >
                  <Minus size={12} /> Unstage All
                </button>
              )}
            </div>
            <div className="staging-file-list">
              {staged.length === 0 ? (
                <div className="muted-empty">Stage files, hunks, or commit via Buckets</div>
              ) : (
                staged.map((file) => {
                  const active =
                    selectedFile?.path === file.path && selectedFile?.staged === file.staged;
                  return (
                    <div
                      key={`s-${file.path}`}
                      className={`list-item ${active ? "active" : ""}`}
                      {...clickable(() => onSelectFile(file))}
                    >
                      <StatusBadge status={file.status} />
                      <span className="mono file-label" style={{ flex: 1 }} title={file.path}>
                        {file.path}
                      </span>
                      <div style={{ display: "flex", alignItems: "center", gap: 4, flexShrink: 0 }}>
                        <button
                          className="btn-icon"
                          disabled={loading}
                          aria-label={`Unstage ${file.path}`}
                          title="Unstage file"
                          onClick={(e) => {
                            e.stopPropagation();
                            onUnstageFile(file.path);
                          }}
                        >
                          <Minus size={12} />
                        </button>
                      </div>
                    </div>
                  );
                })
              )}
            </div>
          </div>

          {/* Commit Composer */}
          <div className="commit-composer card">
            <div className="section-header" style={{ marginBottom: 4 }}>
              <span>Standard Index Commit</span>
              <span
                className="mono"
                style={{
                  fontSize: 11,
                  color:
                    summary.length > 72
                      ? "var(--accent-rose)"
                      : summary.length > 50
                      ? "var(--accent-amber)"
                      : "var(--text-muted)",
                }}
              >
                {summary.length}/72
              </span>
            </div>

            <div style={{ display: "flex", gap: 4, flexWrap: "wrap" }}>
              {CONVENTIONAL_PREFIXES.map((prefix) => (
                <button
                  key={prefix}
                  type="button"
                  className="chip-btn"
                  onClick={() =>
                    setSummary((cur) =>
                      cur.startsWith(prefix) ? cur : `${prefix} ${cur.replace(/^[a-z]+:\s*/i, "")}`
                    )
                  }
                >
                  {prefix}
                </button>
              ))}
            </div>

            <input
              className="repo-input"
              placeholder="Commit summary (Ctrl+Enter to commit)..."
              value={summary}
              onChange={(e) => setSummary(e.target.value)}
              onKeyDown={commitOnCtrlEnter}
              aria-label="Commit summary"
            />

            <textarea
              className="repo-input"
              rows={2}
              style={{ resize: "vertical", minHeight: 48 }}
              placeholder="Optional extended description..."
              value={body}
              onChange={(e) => setBody(e.target.value)}
              onKeyDown={commitOnCtrlEnter}
              aria-label="Commit description"
            />

            <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8 }}>
              <label style={{ display: "flex", alignItems: "center", gap: 6, fontSize: 12, color: "var(--text-secondary)", cursor: "pointer" }}>
                <input
                  type="checkbox"
                  checked={amend}
                  onChange={(e) => setAmend(e.target.checked)}
                />
                Amend last
              </label>

              <button
                className="btn btn-primary"
                disabled={!canCommit}
                title={
                  !canCommit && !loading
                    ? summary.trim().length === 0
                      ? "Write a commit summary first"
                      : "Stage at least one file first"
                    : undefined
                }
                onClick={() => void submitCommit()}
              >
                {amend ? <Check size={14} /> : <Send size={14} />}
                {amend ? "Amend" : `Commit (${staged.length})`}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Right Workbench: Smart Staging Lanes Strip + Visual Diff Viewer */}
      <div className="staging-diff-pane">
        {!zenDiff && (
          <div className="lanes-strip">
            <div className="lanes-strip-header">
              <span style={{ fontSize: 11, fontWeight: 700, textTransform: "uppercase", letterSpacing: "0.08em", color: "var(--text-muted)" }}>
                Smart Staging Lanes & Quarantine (100% Standard Git)
              </span>
              <button className="btn" style={{ padding: "3px 8px", fontSize: 11 }} onClick={addBucket}>
                <Plus size={12} /> New Bucket
              </button>
            </div>

            <div className="lanes-grid">
              {lanes.map((lane) => {
                const isQuarantine = lane.kind === "quarantine";
                const draft = laneDrafts[lane.id] ?? lane.draftSummary ?? "";
                return (
                  <div
                    key={lane.id}
                    className={`lane-card ${dragOverLaneId === lane.id ? "drag-over" : ""} ${
                      isQuarantine ? "lane-quarantine" : ""
                    }`}
                    style={{ borderTopColor: lane.color }}
                    onDragOver={(e) => {
                      e.preventDefault();
                      setDragOverLaneId(lane.id);
                    }}
                    onDragLeave={() => setDragOverLaneId(null)}
                    onDrop={(e) => {
                      e.preventDefault();
                      setDragOverLaneId(null);
                      const filePath = e.dataTransfer.getData("text/gcosmos-file");
                      if (filePath) {
                        void onAssignFileToLane(lane.id, filePath);
                      }
                    }}
                  >
                    <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 6 }}>
                      <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
                        {isQuarantine && <Shield size={13} color={lane.color} />}
                        <strong style={{ fontSize: 12 }}>{lane.name}</strong>
                        <span className="badge">{lane.files.length}</span>
                      </div>
                      {!isQuarantine && lanes.filter((l) => l.kind === "bucket").length > 1 && (
                        <button
                          className="btn-icon danger"
                          title="Delete bucket"
                          onClick={() => void onDeleteLane(lane.id)}
                        >
                          <Trash2 size={11} />
                        </button>
                      )}
                    </div>

                    <div className="lane-files">
                      {lane.files.length === 0 ? (
                        <span style={{ fontSize: 11, color: "var(--text-muted)" }}>
                          {isQuarantine
                            ? "Drop debug/local files here to shield from Stage All"
                            : "Drag unstaged files here to commit atomically"}
                        </span>
                      ) : (
                        lane.files.map((fp) => (
                          <span key={fp} className="lane-file-chip mono">
                            {fp}
                            <button
                              className="chip-x"
                              title="Remove from lane"
                              aria-label={`Remove ${fp} from ${lane.name}`}
                              onClick={() => void onAssignFileToLane(null, fp)}
                            >
                              ×
                            </button>
                          </span>
                        ))
                      )}
                    </div>

                    {!isQuarantine && (
                      <div style={{ display: "flex", gap: 5, marginTop: "auto" }}>
                        <input
                          className="repo-input"
                          style={{ padding: "4px 7px", fontSize: 11 }}
                          placeholder={`Commit msg for ${lane.name}...`}
                          value={draft}
                          onChange={(e) =>
                            setLaneDrafts((prev) => ({ ...prev, [lane.id]: e.target.value }))
                          }
                        />
                        <button
                          className="btn btn-primary"
                          style={{ padding: "4px 8px", fontSize: 11 }}
                          disabled={loading || lane.files.length === 0 || !draft.trim()}
                          onClick={() =>
                            void onCommitLane(lane.id, draft.trim()).then((ok) => {
                              if (ok) {
                                setLaneDrafts((prev) => ({ ...prev, [lane.id]: "" }));
                              }
                            })
                          }
                        >
                          Commit
                        </button>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          </div>
        )}

        {selectedFile?.path.endsWith("/") && !activeDiff && !activeImage ? (
          <div className="diff-empty">
            This is a new folder that Git does not track yet. Stage it to add every file inside.
          </div>
        ) : activeImage ? (
          <ImageDiffViewer image={activeImage} />
        ) : (
          <DiffViewer
            diff={activeDiff}
            mode={diffViewMode}
            zenDiff={zenDiff}
            canStage={Boolean(selectedFile && selectedFile.status !== "untracked")}
            onModeChange={onModeChange}
            onToggleZen={onToggleZen}
            onStageHunk={onStageHunk}
            onStageLines={onStageLines}
          />
        )}
      </div>
    </div>
  );
}
