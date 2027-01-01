import { useCallback, useEffect, useRef, useState } from "react";
import {
  FolderOpen,
  GitBranch,
  HardDrive,
  Layers,
  Package,
  Plus,
  RefreshCw,
  Terminal,
  Trash2,
} from "lucide-react";
import { confirmAction } from "../../components/ConfirmDialog";
import type {
  LfsStatusInfo,
  StackBranchNode,
  SubmoduleInfo,
  WorktreeInfo,
} from "../../bridge/types";
import {
  addWorktree,
  getBranchStacks,
  inspectLfs,
  lfsPull,
  listSubmodules,
  listWorktrees,
  openExternalApp,
  pruneWorktrees,
  removeWorktree,
  restackCascade,
  setStackParent,
  updateSubmodules,
} from "../../bridge/gcosmosBridge";

export function OrbitStudio({
  repoPath,
  loading,
  preferredTerminal = "tcosmos",
  onSwitchRepo,
  onWorktreesChanged,
  onAfterMutation,
  onToast,
  onError,
}: {
  repoPath: string;
  loading: boolean;
  preferredTerminal?: "tcosmos" | "terminal" | "powershell";
  onSwitchRepo: (path: string) => void;
  onWorktreesChanged?: (worktrees: WorktreeInfo[]) => void;
  onAfterMutation: (msg: string) => Promise<void>;
  onToast: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [worktrees, setWorktrees] = useState<WorktreeInfo[]>([]);
  const [stacks, setStacks] = useState<StackBranchNode[]>([]);
  const [submodules, setSubmodules] = useState<SubmoduleInfo[]>([]);
  const [lfs, setLfs] = useState<LfsStatusInfo | null>(null);

  const [newWtBranch, setNewWtBranch] = useState("");
  const [newWtPath, setNewWtPath] = useState("");
  const [busy, setBusy] = useState(false);
  const [restackRoot, setRestackRoot] = useState("main");

  // The parent passes new callbacks on every render. Reading them from a ref keeps a refresh, which
  // renders the parent, from starting the next refresh.
  const callbacks = useRef({ onWorktreesChanged, onError });
  callbacks.current = { onWorktreesChanged, onError };
  const requestRef = useRef(0);

  const refreshAll = useCallback(async () => {
    const request = ++requestRef.current;
    const current = () => request === requestRef.current;
    const load = <T,>(work: Promise<T>, apply: (value: T) => void) =>
      work
        .then((value) => {
          if (current()) apply(value);
        })
        .catch((e) => {
          if (current()) callbacks.current.onError(String(e));
        });
    // Loaded one by one, so that a problem with submodules does not hide the worktrees.
    await Promise.all([
      load(listWorktrees(repoPath), (wts) => {
        setWorktrees(wts);
        callbacks.current.onWorktreesChanged?.(wts);
      }),
      load(getBranchStacks(repoPath), setStacks),
      load(listSubmodules(repoPath), setSubmodules),
      load(inspectLfs(repoPath), setLfs),
    ]);
  }, [repoPath]);

  useEffect(() => {
    setWorktrees([]);
    setStacks([]);
    setSubmodules([]);
    setLfs(null);
    setNewWtPath(`${repoPath}-wt`);
    void refreshAll();
  }, [refreshAll, repoPath]);

  const runAndRefresh = (action: Promise<{ summary: string }>, onDone?: () => void) => {
    setBusy(true);
    return action
      .then(async (r) => {
        onDone?.();
        await onAfterMutation(r.summary);
      })
      .catch((e) => onError(String(e)))
      .finally(() => {
        setBusy(false);
        void refreshAll();
      });
  };

  const openApp = (path: string, app: Parameters<typeof openExternalApp>[1]) =>
    void openExternalApp(path, app)
      .then(onToast)
      .catch((e) => onError(String(e)));

  const removeWithConfirm = async (wt: WorktreeInfo) => {
    const ok = await confirmAction({
      title: "Remove this worktree?",
      message: `The folder ${wt.path} is deleted. The branch ${wt.branch ?? ""} and its commits stay. Git refuses if the folder has uncommitted changes.`,
      confirmLabel: "Remove worktree",
      danger: true,
    });
    if (ok) await runAndRefresh(removeWorktree(repoPath, wt.path, false));
  };

  const linked = stacks.filter((n) => n.parentLinked);

  const restackWithConfirm = async () => {
    const root = restackRoot.trim() || "main";
    const ok = await confirmAction({
      title: `Restack onto ${root}?`,
      message: `These linked branches are rebased, each onto its parent: ${linked
        .map((n) => n.name)
        .join(", ")}. Their commits get new ids, so branches that are already pushed need a force push.`,
      confirmLabel: "Restack",
      danger: true,
    });
    if (ok) await runAndRefresh(restackCascade(repoPath, root));
  };

  return (
    <div className="orbit-grid">
      {/* Worktree Orbit */}
      <div className="card" style={{ display: "flex", flexDirection: "column", gap: 10 }}>
        <div className="section-header" style={{ marginBottom: 0 }}>
          <span style={{ display: "flex", alignItems: "center", gap: 6 }}>
            <Layers size={13} color="var(--accent-coral)" /> Worktree Orbit ({worktrees.length})
          </span>
          <div style={{ display: "flex", gap: 4 }}>
            <button
              className="btn"
              style={{ padding: "3px 8px", fontSize: 11 }}
              title="Prune stale worktree administrative files"
              disabled={loading || busy}
              onClick={() => void runAndRefresh(pruneWorktrees(repoPath))}
            >
              Prune
            </button>
            <button
              className="btn"
              style={{ padding: "3px 8px", fontSize: 11 }}
              title="Refresh worktrees, stacks, submodules & LFS"
              onClick={() => void refreshAll()}
            >
              <RefreshCw size={12} />
            </button>
          </div>
        </div>

        <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr auto", gap: 6 }}>
          <input
            className="repo-input"
            placeholder="New branch (e.g. review/pr-12)"
            aria-label="New branch name"
            value={newWtBranch}
            onChange={(e) => setNewWtBranch(e.target.value)}
          />
          <input
            className="repo-input"
            placeholder="Worktree folder path"
            aria-label="Worktree folder path"
            value={newWtPath}
            onChange={(e) => setNewWtPath(e.target.value)}
          />
          <button
            className="btn btn-primary"
            disabled={loading || busy || !newWtBranch.trim() || !newWtPath.trim()}
            onClick={() =>
              void runAndRefresh(
                addWorktree(repoPath, newWtPath.trim(), newWtBranch.trim(), true, null),
                () => setNewWtBranch("")
              )
            }
          >
            <Plus size={13} /> Create
          </button>
        </div>

        <div style={{ display: "flex", flexDirection: "column", gap: 6, overflowY: "auto", maxHeight: 260 }}>
          {worktrees.map((wt) => (
            <div key={wt.path} className="card" style={{ background: "var(--bg-obsidian)", padding: 8 }}>
              <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8 }}>
                <div style={{ display: "flex", alignItems: "center", gap: 6, minWidth: 0 }}>
                  <span className={`badge ${wt.isMain ? "badge-coral" : "badge-violet"}`}>
                    {wt.branch ?? "detached"}
                  </span>
                  {wt.isMain && <span className="badge">Main</span>}
                  <span className="mono file-label" title={wt.path}>{wt.path}</span>
                </div>
                <div style={{ display: "flex", gap: 4, flexShrink: 0 }}>
                  <button
                    className="btn"
                    style={{ padding: "2px 7px", fontSize: 11 }}
                    onClick={() => onSwitchRepo(wt.path)}
                  >
                    Focus
                  </button>
                  <button
                    className="btn-icon"
                    title="Open in Terminal"
                    aria-label={`Open ${wt.path} in terminal`}
                    onClick={() => openApp(wt.path, preferredTerminal)}
                  >
                    <Terminal size={12} color="var(--accent-sky)" />
                  </button>
                  <button
                    className="btn-icon"
                    title="Open in Explorer"
                    aria-label={`Open ${wt.path} in Explorer`}
                    onClick={() => openApp(wt.path, "explorer")}
                  >
                    <FolderOpen size={12} />
                  </button>
                  {!wt.isMain && (
                    <button
                      className="btn-icon danger"
                      title="Remove worktree"
                      aria-label={`Remove worktree ${wt.path}`}
                      disabled={loading || busy}
                      onClick={() => void removeWithConfirm(wt)}
                    >
                      <Trash2 size={12} />
                    </button>
                  )}
                </div>
              </div>
            </div>
          ))}
        </div>
      </div>

      {/* Local Stacked Branches */}
      <div className="card" style={{ display: "flex", flexDirection: "column", gap: 10 }}>
        <div className="section-header" style={{ marginBottom: 0 }}>
          <span style={{ display: "flex", alignItems: "center", gap: 6 }}>
            <GitBranch size={13} color="var(--accent-violet)" /> Local Stacked Branches ({stacks.length})
          </span>
          <div style={{ display: "flex", gap: 6 }}>
            <input
              className="repo-input"
              style={{ width: 120, padding: "3px 6px", fontSize: 11 }}
              aria-label="Root branch of the stack"
              value={restackRoot}
              onChange={(e) => setRestackRoot(e.target.value)}
            />
            <button
              className="btn btn-primary"
              style={{ padding: "3px 8px", fontSize: 11 }}
              disabled={loading || busy || linked.length === 0}
              title={
                linked.length === 0
                  ? "Set a parent for at least one branch below first"
                  : "Rebase every linked branch onto its parent"
              }
              onClick={() => void restackWithConfirm()}
            >
              Restack Cascade
            </button>
          </div>
        </div>

        <div style={{ display: "flex", flexDirection: "column", gap: 6, overflowY: "auto", maxHeight: 300 }}>
          {stacks.map((node) => (
            <div key={node.name} className="list-item" style={{ background: "var(--bg-obsidian)", padding: "6px 8px" }}>
              <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
                <span className={`badge ${node.isHead ? "badge-coral" : ""}`}>{node.name}</span>
                {node.parentBranch && (
                  <span style={{ fontSize: 11, color: "var(--text-secondary)" }}>
                    {node.parentLinked ? "stacked on" : "compared with"} <strong className="mono">{node.parentBranch}</strong> ({node.aheadOfParent} ahead)
                  </span>
                )}
              </div>
              <select
                className="lane-select"
                aria-label={`Parent of ${node.name}`}
                disabled={loading || busy}
                value={node.parentLinked ? node.parentBranch ?? "" : ""}
                onChange={(e) => {
                  const p = e.target.value || null;
                  void setStackParent(repoPath, node.name, p)
                    .then(() => refreshAll())
                    .catch((err) => onError(String(err)));
                }}
              >
                <option value="">Not linked</option>
                {stacks
                  .filter((other) => other.name !== node.name)
                  .map((other) => (
                    <option key={other.name} value={other.name}>
                      Parent: {other.name}
                    </option>
                  ))}
              </select>
            </div>
          ))}
        </div>
      </div>

      {/* Submodules */}
      <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
        <div className="section-header" style={{ marginBottom: 0 }}>
          <span style={{ display: "flex", alignItems: "center", gap: 6 }}>
            <Package size={13} color="var(--accent-sky)" /> Submodules ({submodules.length})
          </span>
          <button
            className="btn"
            style={{ padding: "3px 8px", fontSize: 11 }}
            disabled={loading}
            onClick={() =>
              void runAndRefresh(updateSubmodules(repoPath, true, true))
            }
          >
            Update --init --recursive
          </button>
        </div>
        {submodules.length === 0 ? (
          <div className="muted-empty">No submodules configured in this repository.</div>
        ) : (
          submodules.map((s) => (
            <div key={s.path} className="list-item" style={{ background: "var(--bg-obsidian)" }}>
              <span className="mono file-label">{s.path}</span>
              <span className="badge">{s.status}</span>
            </div>
          ))
        )}
      </div>

      {/* Git LFS */}
      <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
        <div className="section-header" style={{ marginBottom: 0 }}>
          <span style={{ display: "flex", alignItems: "center", gap: 6 }}>
            <HardDrive size={13} color="var(--accent-emerald)" /> Git LFS
          </span>
          {lfs?.installed && (
            <button
              className="btn"
              style={{ padding: "3px 8px", fontSize: 11 }}
              disabled={loading}
              onClick={() =>
                void runAndRefresh(lfsPull(repoPath))
              }
            >
              LFS Pull
            </button>
          )}
        </div>
        {!lfs?.installed ? (
          <div className="muted-empty">Git LFS not detected on PATH.</div>
        ) : (
          <div style={{ fontSize: 12, color: "var(--text-secondary)", display: "flex", flexDirection: "column", gap: 4 }}>
            <div>{lfs.version}</div>
            <div>Tracked files: <strong>{lfs.trackedFilesCount}</strong></div>
            {lfs.trackedPatterns.length > 0 && (
              <div className="mono" style={{ fontSize: 11, color: "var(--text-muted)" }}>
                {lfs.trackedPatterns.join(", ")}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
