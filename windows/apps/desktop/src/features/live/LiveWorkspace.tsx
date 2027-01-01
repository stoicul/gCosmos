import React from "react";
import {
  ArrowRight,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Clock,
  GitBranch,
  GitCommitHorizontal,
  GitPullRequest,
  Home,
  Layers,
  Pencil,
  Plus,
  Radio,
  Terminal,
} from "lucide-react";
import { clickable } from "../../components/a11y";
import type {
  BranchNetSummary,
  BranchRef,
  CommitDetail,
  FileDiff,
  ForgePullRequest,
  GraphRow,
  ImageDiffData,
  LiveActivityEvent,
  ProjectTabRef,
  RepoSummary,
  WorkingTreeFile,
  WorktreeInfo,
} from "../../bridge/types";
import { useAppStore, type DiffViewMode, type LiveSummaryMode } from "../../stores/appStore";
import { normalizeProjectKey } from "../settings/themes";
import { DiffViewer } from "../diff/DiffViewer";
import { ImageDiffViewer } from "../diff/ImageDiffViewer";

const TWO_DAYS_MS = 48 * 3600 * 1000;

function fileBasename(p: string): string {
  const parts = p.replace(/\\/g, "/").split("/");
  return parts[parts.length - 1] ?? p;
}

function fileDirname(p: string): string {
  const norm = p.replace(/\\/g, "/");
  const idx = norm.lastIndexOf("/");
  return idx > 0 ? norm.slice(0, idx) : "";
}

function wtBasename(p: string): string {
  return p.replace(/\\/g, "/").split("/").filter(Boolean).pop() ?? p;
}

function relativeAgeMs(ms: number): string {
  const diff = Math.max(0, Math.floor((Date.now() - ms) / 1000));
  if (diff < 60) return `${diff}s`;
  if (diff < 3600) return `${Math.floor(diff / 60)}m`;
  if (diff < 86400) return `${Math.floor(diff / 3600)}h`;
  return `${Math.floor(diff / 86400)}d`;
}

function statusBadge(status: WorkingTreeFile["status"]): {
  label: string;
  cls: string;
} {
  switch (status) {
    case "added":
      return { label: "A", cls: "badge-emerald" };
    case "deleted":
      return { label: "D", cls: "badge-rose" };
    case "renamed":
      return { label: "R", cls: "badge-coral" };
    case "untracked":
      return { label: "?", cls: "badge-violet" };
    case "conflicted":
      return { label: "!", cls: "badge-rose" };
    default:
      return { label: "M", cls: "badge-coral" };
  }
}

export const LiveWorkspace: React.FC<{
  projectRoot: string | null;
  summary: RepoSummary | null;
  worktrees: WorktreeInfo[];
  allBranches: BranchRef[];
  currentTab: ProjectTabRef;
  liveActivityByWorktree: Record<string, number>;
  workingTree: WorkingTreeFile[];
  selectedFile: WorkingTreeFile | null;
  activeDiff: FileDiff | null;
  activeImage: ImageDiffData | null;
  selectedCommitOid: string | null;
  commitDetail: CommitDetail | null;
  commitFileDiff: FileDiff | null;
  branchNetSummary: BranchNetSummary | null;
  branchFileDiff: FileDiff | null;
  liveSummaryMode: LiveSummaryMode;
  diffViewMode: DiffViewMode;
  zenDiff: boolean;
  isLive: boolean;
  latestRows: GraphRow[];
  liveEvents: LiveActivityEvent[];
  matchingPr: ForgePullRequest | null;
  activeWorktree: WorktreeInfo | null;
  onSelectTab: (projectRoot: string, tab: ProjectTabRef) => void;
  onCheckoutBranch: (branchName: string) => void;
  onSelectFile: (file: WorkingTreeFile) => void;
  onChangeSummaryMode: (mode: LiveSummaryMode) => void;
  onSelectBranchFile: (filePath: string) => void;
  onSelectCommit: (oid: string) => void;
  onSelectCommitFile: (oid: string, filePath: string) => void;
  onOpenCommitFileFullModal?: (oid: string, filePath: string) => void;
  onOpenCommitFileContextMenu?: (e: React.MouseEvent, oid: string, filePath: string) => void;
  onStageFile: (path: string) => void;
  onOpenTerminal: (path: string) => void;
  onOpenStaging: () => void;
  onOpenPr: (prNumber: number) => void;
  onJumpWorktree: (ev: LiveActivityEvent) => void;
  onModeChange: (mode: DiffViewMode) => void;
  onToggleZen: () => void;
}> = ({
  projectRoot,
  summary,
  worktrees,
  allBranches,
  currentTab,
  liveActivityByWorktree,
  workingTree,
  selectedFile,
  activeDiff,
  activeImage,
  selectedCommitOid,
  commitDetail,
  commitFileDiff,
  branchNetSummary,
  branchFileDiff,
  liveSummaryMode,
  diffViewMode,
  zenDiff,
  isLive,
  latestRows,
  liveEvents,
  matchingPr,
  activeWorktree,
  onSelectTab,
  onCheckoutBranch,
  onSelectFile,
  onChangeSummaryMode,
  onSelectBranchFile,
  onSelectCommit,
  onSelectCommitFile,
  onOpenCommitFileFullModal,
  onOpenCommitFileContextMenu,
  onStageFile,
  onOpenTerminal,
  onOpenStaging,
  onOpenPr,
  onJumpWorktree,
  onModeChange,
  onToggleZen,
}) => {
  const showOlderInLive = useAppStore((s) => s.showOlderInLive);
  const setShowOlderInLive = useAppStore((s) => s.setShowOlderInLive);
  const liveCheckoutsExpanded = useAppStore((s) => s.liveCheckoutsExpanded);
  const setLiveCheckoutsExpanded = useAppStore((s) => s.setLiveCheckoutsExpanded);
  const liveActivityByFile = useAppStore((s) => s.liveActivityByFile);
  const liveFollowEnabled = useAppStore((s) => s.liveFollowEnabled);
  const setLiveFollowEnabled = useAppStore((s) => s.setLiveFollowEnabled);
  const recentActivityTarget = useAppStore((s) => s.recentActivityTarget);
  const setRecentActivityTarget = useAppStore((s) => s.setRecentActivityTarget);

  const checkoutPath = summary?.rootPath ?? activeWorktree?.path;
  const nowMs = Date.now();

  const bestWtActivityMs = (wt: WorktreeInfo) =>
    Math.max(
      liveActivityByWorktree[normalizeProjectKey(wt.path)] ?? 0,
      (wt.lastActivityEpoch ?? 0) * 1000
    );

  const isWtSelected = (wt: WorktreeInfo) =>
    wt.isMain
      ? currentTab.kind === "main"
      : currentTab.kind === "worktree" &&
        normalizeProjectKey(currentTab.path) === normalizeProjectKey(wt.path);

  const visibleWorktrees = worktrees
    .filter((wt) => {
      if (showOlderInLive) return true;
      if (isWtSelected(wt) || (wt.dirtyCount ?? 0) > 0) return true;
      const best = bestWtActivityMs(wt);
      return best > 0 && nowMs - best <= TWO_DAYS_MS;
    })
    .sort((a, b) => {
      const aLive = bestWtActivityMs(a) > 0 && nowMs - bestWtActivityMs(a) <= 180_000;
      const bLive = bestWtActivityMs(b) > 0 && nowMs - bestWtActivityMs(b) <= 180_000;
      if (aLive !== bLive) return aLive ? -1 : 1;
      const actDiff = bestWtActivityMs(b) - bestWtActivityMs(a);
      if (actDiff !== 0) return actDiff;
      if ((a.dirtyCount ?? 0) !== (b.dirtyCount ?? 0)) {
        return (b.dirtyCount ?? 0) - (a.dirtyCount ?? 0);
      }
      return a.isMain === b.isMain ? 0 : a.isMain ? -1 : 1;
    });

  const wtBranchSet = new Set(worktrees.map((w) => w.branch).filter(Boolean));
  const visibleBranches = allBranches
    .filter((b) => {
      if (wtBranchSet.has(b.name)) return false;
      if (showOlderInLive) return true;
      return b.isHead || ((b.lastCommitEpoch ?? 0) * 1000 > 0 && nowMs - (b.lastCommitEpoch ?? 0) * 1000 <= TWO_DAYS_MS);
    })
    .sort((a, b) => {
      if (a.isHead !== b.isHead) return a.isHead ? -1 : 1;
      return (b.lastCommitEpoch ?? 0) - (a.lastCommitEpoch ?? 0);
    });

  const hiddenTotal =
    Math.max(0, worktrees.length - visibleWorktrees.length) +
    Math.max(0, allBranches.filter((b) => !wtBranchSet.has(b.name)).length - visibleBranches.length);

  const visibleEvents = showOlderInLive
    ? liveEvents
    : liveEvents.filter((e) => nowMs - e.timestampMs <= TWO_DAYS_MS);

  return (
    <div className="live-shell">
      {!zenDiff && (
        <div className="live-checkouts-strip">
          <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <button
              type="button"
              className="btn-icon"
              title={liveCheckoutsExpanded ? "Collapse Active Checkouts" : "Expand Active Checkouts"}
              style={{ width: "auto", padding: "0 4px", whiteSpace: "nowrap", gap: 5, fontSize: 10, fontWeight: 700, letterSpacing: "0.06em", color: "var(--text-muted)" }}
              onClick={() => setLiveCheckoutsExpanded(!liveCheckoutsExpanded)}
            >
              {liveCheckoutsExpanded ? <ChevronDown size={12} /> : <ChevronRight size={12} />}
              <span>ACTIVE CHECKOUTS</span>
            </button>
            <span className="badge badge-violet">{visibleWorktrees.length} WT</span>
            {visibleBranches.length > 0 && (
              <span className="badge badge-emerald">{visibleBranches.length} BR</span>
            )}
            {!liveCheckoutsExpanded && (
              <span className="badge badge-coral">{summary?.headRef ?? "Detached"}</span>
            )}
            <div style={{ flex: 1 }} />
            {recentActivityTarget && (
              <button
                type="button"
                className="chip-btn"
                style={{
                  display: "inline-flex",
                  alignItems: "center",
                  gap: 5,
                  fontSize: 10.5,
                  borderColor: "rgba(16, 185, 129, 0.55)",
                  background: "rgba(16, 185, 129, 0.14)",
                  color: "var(--accent-emerald)",
                }}
                onClick={() => {
                  const t = recentActivityTarget;
                  setRecentActivityTarget(null);
                  onSelectTab(
                    t.projectRoot,
                    t.isMain ? { kind: "main" } : { kind: "worktree", path: t.worktreePath }
                  );
                }}
                title="Jump to actively changing project & worktree"
              >
                <span className="pr-check-dot" style={{ background: "var(--accent-emerald)" }} />
                <span>Active: {recentActivityTarget.label}</span>
                <ArrowRight size={10} />
              </button>
            )}
            <button
              type="button"
              className="chip-btn"
              style={{
                display: "inline-flex",
                alignItems: "center",
                gap: 5,
                fontSize: 10.5,
                borderColor: liveFollowEnabled ? "rgba(16, 185, 129, 0.55)" : undefined,
                background: liveFollowEnabled ? "rgba(16, 185, 129, 0.14)" : undefined,
                color: liveFollowEnabled ? "var(--accent-emerald)" : undefined,
              }}
              title={
                liveFollowEnabled
                  ? "Live Follow ON: Automatically focuses & refreshes worktrees when modified in an editor or terminal"
                  : "Live Follow OFF: Click to automatically follow active worktree changes"
              }
              onClick={() => setLiveFollowEnabled(!liveFollowEnabled)}
            >
              <span
                className="pr-check-dot"
                style={{ background: liveFollowEnabled ? "var(--accent-emerald)" : "var(--text-muted)" }}
              />
              <span>Live Follow</span>
            </button>
            <button
              type="button"
              className={`chip-btn ${showOlderInLive ? "active" : ""}`}
              style={{ display: "inline-flex", alignItems: "center", gap: 4, fontSize: 10.5 }}
              onClick={() => setShowOlderInLive(!showOlderInLive)}
              title="Include worktrees, branches, and projects untouched for more than 2 days"
            >
              <Clock size={10} />
              <span>
                {showOlderInLive
                  ? "Showing all ages"
                  : hiddenTotal > 0
                    ? `Show older >2d (${hiddenTotal})`
                    : "Only ≤2d"}
              </span>
            </button>
          </div>

          {liveCheckoutsExpanded && (
            <div className="live-checkouts-scroll">
              {projectRoot &&
                visibleWorktrees.map((wt) => {
                  const selected = isWtSelected(wt);
                  const best = bestWtActivityMs(wt);
                  const wtLive = best > 0 && nowMs - best <= 180_000;
                  const label = wt.branch ?? wtBasename(wt.path);
                  return (
                    <div
                      key={wt.path}
                      className={`live-checkout-pill ${selected ? "active" : ""} ${wtLive ? "is-live" : ""}`}
                      {...clickable(() =>
                        onSelectTab(
                          projectRoot,
                          wt.isMain ? { kind: "main" } : { kind: "worktree", path: wt.path }
                        )
                      )}
                      title={wt.path}
                    >
                      {wtLive ? (
                        <span className="pr-check-dot" style={{ background: "var(--accent-emerald)" }} />
                      ) : wt.isMain ? (
                        <Home size={10} color="var(--accent-coral)" />
                      ) : (
                        <Layers size={10} color="var(--accent-violet)" />
                      )}
                      <span className="live-checkout-label">{label}</span>
                      {(wt.dirtyCount ?? 0) > 0 && (
                        <span className="mono" style={{ fontSize: 10, fontWeight: 700, color: "var(--accent-coral)" }}>
                          {wt.dirtyCount}M
                        </span>
                      )}
                      {best > 0 && (
                        <span className="mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                          {relativeAgeMs(best)}
                        </span>
                      )}
                    </div>
                  );
                })}

              {visibleWorktrees.length > 0 && visibleBranches.length > 0 && (
                <div style={{ width: 1, height: 18, background: "var(--border-subtle)", flexShrink: 0 }} />
              )}

              {visibleBranches.slice(0, 16).map((b) => {
                const isBranchLive = Boolean(b.isHead && isLive);
                return (
                <div
                  key={b.fullName}
                  className={`live-checkout-pill ${b.isHead ? "active" : ""} ${isBranchLive ? "is-live" : ""}`}
                  {...clickable(() => !b.isHead && onCheckoutBranch(b.name))}
                  title={b.isHead ? `Current branch (${b.name})` : `Click to checkout ${b.name}`}
                >
                  {isBranchLive ? (
                    <span className="pr-check-dot" style={{ background: "var(--accent-emerald)" }} />
                  ) : (
                    <GitBranch size={10} color={b.isHead ? "var(--accent-coral)" : "var(--text-secondary)"} />
                  )}
                  <span className="live-checkout-label">{b.name}</span>
                  {(b.lastCommitEpoch ?? 0) > 0 && (
                    <span className="mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                      {relativeAgeMs((b.lastCommitEpoch ?? 0) * 1000)}
                    </span>
                  )}
                </div>
                );
              })}

              {visibleBranches.length > 16 && (
                <span className="hint-text" title="The History view lists every branch">
                  +{visibleBranches.length - 16} more in History
                </span>
              )}

              {visibleWorktrees.length === 0 && visibleBranches.length === 0 && (
                <span style={{ fontSize: 11, color: "var(--text-muted)" }}>
                  No worktrees or branches modified in the last 2 days.
                </span>
              )}
            </div>
          )}
        </div>
      )}

      <div className={`live-workspace ${zenDiff ? "zen-diff" : ""}`}>
        {!zenDiff && (
          <div className="live-center-pane">
            <div className="live-status-card">
              <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8 }}>
                <div style={{ display: "flex", alignItems: "center", gap: 7, minWidth: 0 }}>
                  <span
                    className="pr-check-dot"
                    style={{ background: isLive ? "var(--accent-emerald)" : "var(--accent-coral)" }}
                  />
                  <strong style={{ fontSize: 13, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                    {summary?.headRef ?? "Detached HEAD"}
                  </strong>
                </div>
                {(() => {
                  const wtActMs = activeWorktree ? bestWtActivityMs(activeWorktree) : 0;
                  const statusLabel = isLive
                    ? "LIVE"
                    : wtActMs > 0
                      ? `${relativeAgeMs(wtActMs)} ago`
                      : "IDLE";
                  return (
                    <span
                      className={`badge ${isLive ? "badge-emerald" : ""}`}
                      style={
                        isLive
                          ? undefined
                          : { color: "var(--text-secondary)", background: "rgba(var(--bg-elevated-rgb), 0.7)" }
                      }
                    >
                      {statusLabel}
                    </span>
                  );
                })()}
              </div>

              {checkoutPath && (
                <div
                  className="mono"
                  style={{ fontSize: 10.5, color: "var(--text-muted)", overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}
                  title={checkoutPath}
                >
                  {checkoutPath}
                </div>
              )}

              <div style={{ display: "flex", flexWrap: "wrap", gap: 5 }}>
                {checkoutPath && (
                  <button
                    className="btn"
                    style={{ padding: "3px 8px", fontSize: 11 }}
                    onClick={() => onOpenTerminal(checkoutPath)}
                  >
                    <Terminal size={11} /> Terminal
                  </button>
                )}
                <button
                  className="btn"
                  style={{ padding: "3px 8px", fontSize: 11 }}
                  onClick={onOpenStaging}
                >
                  <GitCommitHorizontal size={11} /> Staging ({workingTree.length})
                </button>
                {matchingPr && (
                  <button
                    className="btn"
                    style={{ padding: "3px 8px", fontSize: 11, color: "var(--accent-emerald)" }}
                    onClick={() => onOpenPr(matchingPr.number)}
                  >
                    <GitPullRequest size={11} /> PR #{matchingPr.number}
                  </button>
                )}
              </div>
            </div>

            <div className="live-scroll-body">
              <div>
                <div className="section-header">
                  <span>Live Changed Files ({workingTree.length})</span>
                  {activeDiff && (
                    <span className="badge badge-emerald mono">
                      +{activeDiff.additions} -{activeDiff.deletions}
                    </span>
                  )}
                </div>

                {workingTree.length === 0 ? (
                  (() => {
                    const recentCommits = latestRows
                      .filter((r) => showOlderInLive || nowMs - r.commit.timestampEpoch * 1000 <= TWO_DAYS_MS)
                      .slice(0, 5);
                    const shownCommits = recentCommits.length > 0 ? recentCommits : latestRows.slice(0, 1);
                    if (!branchNetSummary && shownCommits.length === 0) {
                      return (
                        <div className="card">
                          <div className="muted-empty" style={{ padding: 0 }}>
                            No uncommitted changes. New edits show up here as they happen.
                          </div>
                        </div>
                      );
                    }
                    const renderFileList = (
                      files: CommitDetail["files"],
                      activePath: string | null | undefined,
                      onPick: (path: string) => void,
                      commitOid?: string
                    ) =>
                      files.map((f) => {
                        const isSel = activePath === f.path;
                        const badgeChar = (f.status[0] ?? "M").toUpperCase();
                        const badgeCls =
                          badgeChar === "A"
                            ? "badge-emerald"
                            : badgeChar === "D"
                              ? "badge-rose"
                              : "badge-coral";
                        const dir = fileDirname(f.path);
                        return (
                          <div
                            key={f.path}
                            className={`list-item ${isSel ? "active" : ""}`}
                            {...clickable(() => onPick(f.path))}
                            onDoubleClick={(e) => {
                              if (commitOid && onOpenCommitFileFullModal) {
                                e.stopPropagation();
                                onOpenCommitFileFullModal(commitOid, f.path);
                              }
                            }}
                            onContextMenu={(e) => {
                              if (commitOid && onOpenCommitFileContextMenu) {
                                onOpenCommitFileContextMenu(e, commitOid, f.path);
                              }
                            }}
                            style={{
                              padding: "6px 8px",
                              border: "1px solid var(--border-subtle)",
                              background: isSel ? undefined : "rgba(var(--bg-elevated-rgb), 0.45)",
                            }}
                          >
                            <div style={{ display: "flex", alignItems: "center", gap: 7, minWidth: 0, flex: 1 }}>
                              <span className={`badge ${badgeCls}`}>{badgeChar}</span>
                              <div style={{ minWidth: 0, flex: 1 }}>
                                <div className="file-label mono" style={{ fontWeight: isSel ? 700 : 500 }}>
                                  {fileBasename(f.path)}
                                </div>
                                {dir && (
                                  <div className="file-label mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                                    {dir}
                                  </div>
                                )}
                              </div>
                            </div>
                            <span className="mono" style={{ fontSize: 10.5, flexShrink: 0 }}>
                              {f.additions > 0 && <span style={{ color: "var(--accent-emerald)" }}>+{f.additions} </span>}
                              {f.deletions > 0 && <span style={{ color: "var(--accent-rose)" }}>-{f.deletions}</span>}
                            </span>
                          </div>
                        );
                      });

                    return (
                      <div style={{ display: "flex", flexDirection: "column", gap: 10 }}>
                        {branchNetSummary && (
                          <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
                            <button
                              className={`chip-btn ${liveSummaryMode === "overall" ? "active" : ""}`}
                              onClick={() => onChangeSummaryMode("overall")}
                            >
                              Overall ({branchNetSummary.files.length})
                            </button>
                            <button
                              className={`chip-btn ${liveSummaryMode === "perCommit" ? "active" : ""}`}
                              onClick={() => onChangeSummaryMode("perCommit")}
                            >
                              By Commit
                            </button>
                            <span className="mono" style={{ marginLeft: "auto", fontSize: 10.5, color: "var(--accent-emerald)", fontWeight: 600 }}>
                              +{branchNetSummary.totalAdditions} -{branchNetSummary.totalDeletions}
                            </span>
                          </div>
                        )}

                        {branchNetSummary && liveSummaryMode === "overall" && (
                          <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
                            <div className="section-header">
                              <span>
                                Final Diff vs {branchNetSummary.baseRef} ({branchNetSummary.commitCount} commit{branchNetSummary.commitCount === 1 ? "" : "s"})
                              </span>
                            </div>
                            {renderFileList(
                              branchNetSummary.files,
                              branchFileDiff?.path,
                              onSelectBranchFile
                            )}
                          </div>
                        )}

                        {(!branchNetSummary || liveSummaryMode === "perCommit") &&
                          commitDetail &&
                          commitDetail.commit.oid === selectedCommitOid && (
                          <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
                            <div className="section-header">
                              <span>
                                Commit Files ({commitDetail.files.length}) · {commitDetail.commit.shortOid}
                              </span>
                              {commitFileDiff && (
                                <span className="badge badge-emerald mono">
                                  +{commitFileDiff.additions} -{commitFileDiff.deletions}
                                </span>
                              )}
                            </div>
                            {renderFileList(
                              commitDetail.files,
                              commitFileDiff?.path,
                              (p) => onSelectCommitFile(commitDetail.commit.oid, p),
                              commitDetail.commit.oid
                            )}
                          </div>
                        )}

                        {shownCommits.length > 0 && (
                          <div className="card" style={{ display: "flex", flexDirection: "column", gap: 5 }}>
                            <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", fontSize: 9.5, fontWeight: 700, color: "var(--text-muted)", letterSpacing: "0.06em" }}>
                              <span>RECENT COMMITS</span>
                              <span style={{ color: "var(--text-muted)", fontWeight: 500 }}>Click to inspect commit</span>
                            </div>
                            {shownCommits.map((row) => {
                              const isCommitSel = liveSummaryMode === "perCommit" && selectedCommitOid === row.commit.oid;
                              return (
                                <div
                                  key={row.commit.oid}
                                  className={`list-item ${isCommitSel ? "active" : ""}`}
                                  {...clickable(() => onSelectCommit(row.commit.oid))}
                                  style={{ padding: "5px 7px", gap: 6 }}
                                >
                                  <span className="mono" style={{ color: isCommitSel ? "var(--accent-coral)" : "var(--text-secondary)", fontWeight: 600, fontSize: 10.5 }}>
                                    {row.commit.shortOid}
                                  </span>
                                  <span className="file-label" style={{ flex: 1, fontSize: 11, fontWeight: isCommitSel ? 600 : 400 }}>
                                    {row.commit.summary}
                                  </span>
                                  <span className="mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                                    {relativeAgeMs(row.commit.timestampEpoch * 1000)}
                                  </span>
                                </div>
                              );
                            })}
                          </div>
                        )}
                      </div>
                    );
                  })()
                ) : (
                  <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
                    {workingTree.map((file) => {
                      const isSelected =
                        selectedFile?.path === file.path && selectedFile?.staged === file.staged;
                      const fileLiveAt = checkoutPath
                        ? liveActivityByFile[`${normalizeProjectKey(checkoutPath)}::${file.path}`] ?? 0
                        : 0;
                      const isFileLive = fileLiveAt > 0 && nowMs - fileLiveAt <= 180_000;
                      const badge = statusBadge(file.status);
                      const dir = fileDirname(file.path);
                      return (
                        <div
                          key={`${file.staged ? "s" : "u"}:${file.path}`}
                          className={`list-item ${isSelected ? "active" : ""} ${isFileLive ? "live-lit" : ""}`}
                          {...clickable(() => onSelectFile(file))}
                          style={{
                            padding: "6px 8px",
                            border: isFileLive ? "1px solid rgba(52, 211, 153, 0.7)" : "1px solid var(--border-subtle)",
                            background: isFileLive
                              ? "rgba(16, 185, 129, 0.12)"
                              : isSelected
                                ? undefined
                                : "rgba(var(--bg-elevated-rgb), 0.45)",
                          }}
                        >
                          <div style={{ display: "flex", alignItems: "center", gap: 7, minWidth: 0, flex: 1 }}>
                            <span className={`badge ${badge.cls}`}>{badge.label}</span>
                            <div style={{ minWidth: 0, flex: 1 }}>
                              <div className="file-label mono" style={{ fontWeight: isSelected || isFileLive ? 700 : 500 }}>
                                {fileBasename(file.path)}
                              </div>
                              {dir && (
                                <div className="file-label mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                                  {dir}
                                </div>
                              )}
                            </div>
                          </div>
                          {isFileLive ? (
                            <span className="badge badge-emerald">LIVE</span>
                          ) : fileLiveAt > 0 ? (
                            <span className="mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                              {relativeAgeMs(fileLiveAt)} ago
                            </span>
                          ) : null}
                          {file.staged && <span className="badge badge-emerald">Staged</span>}
                        </div>
                      );
                    })}
                  </div>
                )}
              </div>

              <div style={{ borderTop: "1px solid var(--border-subtle)", paddingTop: 10 }}>
                <div className="section-header">
                  <span>Live Activity ({visibleEvents.length})</span>
                </div>
                {visibleEvents.length === 0 ? (
                  <div className="muted-empty">
                    Activity across local worktrees, editors, and terminals (new worktrees, edits, commits, branch switches) will stream here live.
                  </div>
                ) : (
                  <div style={{ display: "flex", flexDirection: "column", gap: 5 }}>
                    {visibleEvents.map((ev) => (
                      <div
                        key={ev.id}
                        className="live-event-item"
                        {...clickable(() => onJumpWorktree(ev))}
                        title={`Jump to ${ev.worktreeLabel}`}
                      >
                        <div style={{ marginTop: 2 }}>
                          {ev.kind === "worktreeCreated" && <Layers size={12} color="var(--accent-violet)" />}
                          {ev.kind === "filesChanged" && <Pencil size={12} color="var(--accent-amber)" />}
                          {ev.kind === "commitLanded" && <CheckCircle2 size={12} color="var(--accent-emerald)" />}
                          {ev.kind === "branchSwitched" && <GitBranch size={12} color="var(--accent-sky)" />}
                          {ev.kind === "prUpdated" && <GitPullRequest size={12} color="var(--accent-emerald)" />}
                        </div>
                        <div style={{ minWidth: 0, flex: 1 }}>
                          <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 6 }}>
                            <span style={{ display: "inline-flex", alignItems: "center", gap: 5, minWidth: 0 }}>
                              {ev.projectName && (
                                <strong style={{ fontSize: 10, color: "var(--accent-coral)" }}>{ev.projectName}</strong>
                              )}
                              <strong style={{ fontSize: 11 }}>{ev.worktreeLabel}</strong>
                            </span>
                            <span className="mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                              {new Date(ev.timestampMs).toLocaleTimeString()}
                            </span>
                          </div>
                          <div style={{ fontSize: 11, color: "var(--text-secondary)" }}>
                            {ev.summary}
                          </div>
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>
          </div>
        )}

        <div className="live-diff-pane">
          {activeImage ? (
            <ImageDiffViewer image={activeImage} />
          ) : activeDiff ? (
            <div style={{ display: "flex", flexDirection: "column", flex: 1, minHeight: 0 }}>
              {!activeDiff.staged && selectedFile && (
                <div
                  style={{
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "space-between",
                    padding: "6px 10px",
                    background: "rgba(16, 185, 129, 0.1)",
                    borderBottom: "1px solid var(--border-subtle)",
                  }}
                >
                  <span style={{ display: "inline-flex", alignItems: "center", gap: 6, fontSize: 11, fontWeight: 600, color: "var(--accent-emerald)" }}>
                    <Radio size={12} /> Streaming Live Diff
                  </span>
                  <button
                    className="btn btn-primary"
                    style={{ padding: "3px 9px", fontSize: 11 }}
                    onClick={() => onStageFile(selectedFile.path)}
                  >
                    <Plus size={11} /> Stage File
                  </button>
                </div>
              )}
              <div style={{ flex: 1, minHeight: 0, display: "flex", flexDirection: "column" }}>
                <DiffViewer
                  diff={activeDiff}
                  mode={diffViewMode}
                  zenDiff={zenDiff}
                  canStage={false}
                  onModeChange={onModeChange}
                  onToggleZen={onToggleZen}
                />
              </div>
            </div>
          ) : liveSummaryMode === "overall" && branchFileDiff ? (
            <div style={{ display: "flex", flexDirection: "column", flex: 1, minHeight: 0 }}>
              <div
                style={{
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "space-between",
                  padding: "6px 10px",
                  background: "rgba(var(--accent-coral-rgb, 255, 111, 79), 0.1)",
                  borderBottom: "1px solid var(--border-subtle)",
                  gap: 8,
                }}
              >
                <span style={{ display: "inline-flex", alignItems: "center", gap: 6, fontSize: 11, fontWeight: 600, minWidth: 0 }}>
                  <Layers size={12} color="var(--accent-coral)" />
                  {branchNetSummary ? (
                    <>
                      <span className="mono" style={{ color: "var(--accent-coral)" }}>
                        vs {branchNetSummary.baseRef}
                      </span>
                      <span className="file-label">
                        Overall Branch Diff ({branchNetSummary.commitCount} commit{branchNetSummary.commitCount === 1 ? "" : "s"})
                      </span>
                    </>
                  ) : (
                    <span>Overall Branch Diff</span>
                  )}
                </span>
                <span className="mono" style={{ fontSize: 11, color: "var(--accent-emerald)", flexShrink: 0 }}>
                  +{branchFileDiff.additions} -{branchFileDiff.deletions}
                </span>
              </div>
              <div style={{ flex: 1, minHeight: 0, display: "flex", flexDirection: "column" }}>
                <DiffViewer
                  diff={branchFileDiff}
                  mode={diffViewMode}
                  zenDiff={zenDiff}
                  canStage={false}
                  onModeChange={onModeChange}
                  onToggleZen={onToggleZen}
                />
              </div>
            </div>
          ) : commitFileDiff &&
            commitDetail &&
            commitDetail.commit.oid === selectedCommitOid &&
            commitDetail.files.some((f) => f.path === commitFileDiff.path) ? (
            <div style={{ display: "flex", flexDirection: "column", flex: 1, minHeight: 0 }}>
              <div
                style={{
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "space-between",
                  padding: "6px 10px",
                  background: "rgba(var(--accent-coral-rgb, 255, 111, 79), 0.1)",
                  borderBottom: "1px solid var(--border-subtle)",
                  gap: 8,
                }}
              >
                <span style={{ display: "inline-flex", alignItems: "center", gap: 6, fontSize: 11, fontWeight: 600, minWidth: 0 }}>
                  <CheckCircle2 size={12} color="var(--accent-coral)" />
                  {commitDetail ? (
                    <>
                      <span className="mono" style={{ color: "var(--accent-coral)" }}>
                        {commitDetail.commit.shortOid}
                      </span>
                      <span className="file-label">{commitDetail.commit.summary}</span>
                    </>
                  ) : (
                    <span>Committed Diff</span>
                  )}
                </span>
                <span className="mono" style={{ fontSize: 11, color: "var(--accent-emerald)", flexShrink: 0 }}>
                  +{commitFileDiff.additions} -{commitFileDiff.deletions}
                </span>
              </div>
              <div style={{ flex: 1, minHeight: 0, display: "flex", flexDirection: "column" }}>
                <DiffViewer
                  diff={commitFileDiff}
                  mode={diffViewMode}
                  zenDiff={zenDiff}
                  canStage={false}
                  onModeChange={onModeChange}
                  onToggleZen={onToggleZen}
                />
              </div>
            </div>
          ) : (
            <div style={{ flex: 1, display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: 8, padding: 24, textAlign: "center" }}>
              <Radio size={28} color="var(--accent-emerald)" />
              <strong style={{ fontSize: 14 }}>Live Code View Ready</strong>
              <div style={{ fontSize: 12, color: "var(--text-muted)", maxWidth: 360 }}>
                Select a changed file on the left, or start editing. The diff appears here by itself.
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
