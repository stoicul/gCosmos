import React, { useEffect, useState } from "react";
import {
  GitBranch,
  GitPullRequest,
  Layers,
  Palette,
  Plus,
  RefreshCw,
  RotateCcw,
  Terminal,
  Trash2,
  X,
} from "lucide-react";
import type { ProjectTabRef } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";
import { normalizeProjectKey, resolveEffectiveAppearance } from "../settings/themes";

function checkStatusColor(checksState: string): string {
  const s = checksState.toUpperCase();
  if (s.includes("FAIL") || s.includes("ERROR") || s.includes("CANCEL")) return "#f43f5e";
  if (s.includes("PEND") || s.includes("PROGRESS") || s.includes("QUEUE")) return "#fbbf24";
  if (s.includes("SUCCESS") || s.includes("PASS")) return "#34d399";
  return "#64748b";
}

function basename(path: string): string {
  const parts = path.replace(/\\/g, "/").split("/").filter(Boolean);
  return parts[parts.length - 1] ?? path;
}

export const ProjectTabBar: React.FC<{
  onSelectTab: (projectRoot: string, tab: ProjectTabRef) => void;
  onRefreshPrs: (projectRoot: string) => void;
  onCreateWorktree: (projectRoot: string, branch: string, wtPath: string) => Promise<boolean>;
  onRemoveWorktree: (projectRoot: string, wtPath: string) => void;
  onOpenTerminal: (path: string) => void;
}> = ({
  onSelectTab,
  onRefreshPrs,
  onCreateWorktree,
  onRemoveWorktree,
  onOpenTerminal,
}) => {
  const activeProjectRoot = useAppStore((s) => s.activeProjectRoot);
  const workspaceRepos = useAppStore((s) => s.workspaceRepos);
  const summary = useAppStore((s) => s.summary);
  const settings = useAppStore((s) => s.settings);
  const worktreesByProject = useAppStore((s) => s.worktreesByProject);
  const prsByProject = useAppStore((s) => s.prsByProject);
  const prLoadingByProject = useAppStore((s) => s.prLoadingByProject);
  const activeTabByProject = useAppStore((s) => s.activeTabByProject);
  const closedPrNumbersByProject = useAppStore((s) => s.closedPrNumbersByProject);

  const closePrTab = useAppStore((s) => s.closePrTab);
  const reopenAllPrTabs = useAppStore((s) => s.reopenAllPrTabs);
  const setSettingsOpen = useAppStore((s) => s.setSettingsOpen);

  const [addingWt, setAddingWt] = useState(false);
  const [wtBranch, setWtBranch] = useState("");
  const [wtPath, setWtPath] = useState("");
  const [creatingWt, setCreatingWt] = useState(false);

  useEffect(() => {
    if (activeProjectRoot) {
      setWtPath(`${activeProjectRoot}-wt`);
      setAddingWt(false);
    }
  }, [activeProjectRoot]);

  if (!activeProjectRoot) return null;

  const key = normalizeProjectKey(activeProjectRoot);
  const projectRepo = workspaceRepos.find(
    (r) => normalizeProjectKey(r.rootPath) === key
  );
  const projectName = projectRepo?.repoName ?? basename(activeProjectRoot);
  const allWorktrees = worktreesByProject[key] ?? [];
  const linkedWorktrees = allWorktrees.filter((w) => !w.isMain);
  const mainWorktree = allWorktrees.find((w) => w.isMain);
  const prs = prsByProject[key] ?? [];
  const closedNums = closedPrNumbersByProject[key] ?? [];
  const visiblePrs = prs.filter((p) => !closedNums.includes(p.number));
  const hiddenCount = prs.length - visiblePrs.length;
  const prLoading = Boolean(prLoadingByProject[key]);

  const currentTab: ProjectTabRef = activeTabByProject[key] ?? { kind: "main" };
  const resolved = resolveEffectiveAppearance(
    settings,
    activeProjectRoot,
    currentTab.kind === "worktree" ? currentTab.path : null
  );

  const mainBranchLabel =
    currentTab.kind === "main"
      ? summary?.headRef ?? projectRepo?.headRef ?? mainWorktree?.branch ?? "main"
      : mainWorktree?.branch ?? projectRepo?.headRef ?? "main";

  const handleSpawnWorktree = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!wtBranch.trim() || !wtPath.trim()) return;
    setCreatingWt(true);
    try {
      const ok = await onCreateWorktree(activeProjectRoot, wtBranch.trim(), wtPath.trim());
      if (ok) {
        setWtBranch("");
        setAddingWt(false);
      }
    } finally {
      setCreatingWt(false);
    }
  };

  return (
    <div className="project-tabbar-wrap">
      <div className="project-tabbar" role="tablist" aria-label="Project worktrees and pull requests">
        <div className="project-tabs-scroll">
          {/* Main Repo Tab */}
          <button
            role="tab"
            aria-selected={currentTab.kind === "main"}
            className={`project-tab ${currentTab.kind === "main" ? "active" : ""}`}
            style={
              currentTab.kind === "main"
                ? ({ borderBottomColor: resolved.accentPrimary } as React.CSSProperties)
                : undefined
            }
            onClick={() => onSelectTab(activeProjectRoot, { kind: "main" })}
            title={activeProjectRoot}
          >
            <span
              className="project-color-dot"
              style={{ background: resolved.accentPrimary }}
            />
            <span className="project-tab-label">{projectName}</span>
            <span className="project-tab-chip">
              <GitBranch size={10} /> {mainBranchLabel}
            </span>
          </button>

          {/* Linked Worktree Tabs */}
          {linkedWorktrees.map((wt) => {
            const isSelected =
              currentTab.kind === "worktree" &&
              normalizeProjectKey(currentTab.path) === normalizeProjectKey(wt.path);
            const wtLabel = wt.branch ?? basename(wt.path);
            return (
              <div
                key={wt.path}
                role="tab"
                aria-selected={isSelected}
                className={`project-tab project-tab-worktree ${isSelected ? "active" : ""}`}
                style={
                  isSelected
                    ? ({ borderBottomColor: "var(--accent-violet)" } as React.CSSProperties)
                    : undefined
                }
                onClick={() =>
                  onSelectTab(activeProjectRoot, { kind: "worktree", path: wt.path })
                }
                title={`Worktree: ${wt.path}`}
              >
                <Layers size={11} color="var(--accent-violet)" />
                <span className="project-tab-label">WT: {wtLabel}</span>
                <span className="project-tab-actions">
                  <button
                    className="btn-icon"
                    title="Open worktree in terminal"
                    onClick={(e) => {
                      e.stopPropagation();
                      onOpenTerminal(wt.path);
                    }}
                  >
                    <Terminal size={10} />
                  </button>
                  <button
                    className="btn-icon danger"
                    title="Remove worktree"
                    onClick={(e) => {
                      e.stopPropagation();
                      if (window.confirm(`Remove worktree "${wt.path}"?`)) {
                        onRemoveWorktree(activeProjectRoot, wt.path);
                      }
                    }}
                  >
                    <Trash2 size={10} />
                  </button>
                </span>
              </div>
            );
          })}

          {/* Open Pull Request Tabs */}
          {visiblePrs.map((pr) => {
            const isSelected =
              currentTab.kind === "pr" && currentTab.number === pr.number;
            return (
              <div
                key={pr.number}
                role="tab"
                aria-selected={isSelected}
                className={`project-tab project-tab-pr ${isSelected ? "active" : ""}`}
                style={
                  isSelected
                    ? ({ borderBottomColor: "#34d399" } as React.CSSProperties)
                    : undefined
                }
                onClick={() =>
                  onSelectTab(activeProjectRoot, { kind: "pr", number: pr.number })
                }
                title={`PR #${pr.number}: ${pr.title} (${pr.headRef}${pr.author ? ` · @${pr.author}` : ""})`}
              >
                <span
                  className="pr-check-dot"
                  style={{ background: checkStatusColor(pr.checksState) }}
                  title={`Checks: ${pr.checksState}`}
                />
                <GitPullRequest size={11} color="#34d399" />
                <span className="project-tab-label">
                  #{pr.number} {pr.title}
                </span>
                {pr.isDraft && <span className="project-tab-chip">Draft</span>}
                <button
                  className="btn-icon"
                  title="Close PR tab"
                  onClick={(e) => {
                    e.stopPropagation();
                    closePrTab(activeProjectRoot, pr.number);
                  }}
                >
                  <X size={10} />
                </button>
              </div>
            );
          })}
        </div>

        <div className="project-tabbar-controls">
          <button
            className={`btn ${addingWt ? "btn-active" : ""}`}
            style={{ padding: "3px 8px", fontSize: 11 }}
            title="New Linked Worktree Tab"
            onClick={() => setAddingWt((v) => !v)}
          >
            <Plus size={11} /> Worktree
          </button>

          {hiddenCount > 0 && (
            <button
              className="btn"
              style={{ padding: "3px 7px", fontSize: 11 }}
              title="Reopen closed PR tabs"
              onClick={() => reopenAllPrTabs(activeProjectRoot)}
            >
              <RotateCcw size={11} /> +{hiddenCount} PRs
            </button>
          )}

          <button
            className="btn"
            style={{ padding: "3px 8px", fontSize: 11 }}
            disabled={prLoading}
            title="Refresh Open PRs via gh CLI"
            onClick={() => onRefreshPrs(activeProjectRoot)}
          >
            <RefreshCw size={11} className={prLoading ? "spin" : undefined} />
            <span>PRs ({prs.length})</span>
          </button>

          <button
            className="btn-icon"
            title="Customize Project Theme & Colors"
            onClick={() => setSettingsOpen(true, "projects", activeProjectRoot)}
          >
            <Palette
              size={13}
              color={resolved.hasProjectOverride ? resolved.accentPrimary : undefined}
            />
          </button>
        </div>
      </div>

      {addingWt && (
        <form className="worktree-popover-bar" onSubmit={(e) => void handleSpawnWorktree(e)}>
          <Layers size={13} color="var(--accent-violet)" />
          <span style={{ fontSize: 11, fontWeight: 600 }}>New Worktree Tab:</span>
          <input
            className="repo-input"
            style={{ width: 200, padding: "4px 8px", fontSize: 11 }}
            placeholder="Branch name (e.g. feat/new-ui)"
            value={wtBranch}
            onChange={(e) => {
              const val = e.target.value;
              setWtBranch(val);
              const slug = val.trim().replace(/[^a-zA-Z0-9_-]+/g, "-").replace(/^-+|-+$/g, "");
              if (slug) {
                setWtPath(`${activeProjectRoot}-${slug}`);
              }
            }}
            autoFocus
          />
          <input
            className="repo-input"
            style={{ flex: 1, minWidth: 200, padding: "4px 8px", fontSize: 11 }}
            placeholder="Worktree folder path"
            value={wtPath}
            onChange={(e) => setWtPath(e.target.value)}
          />
          <button
            className="btn btn-primary"
            style={{ padding: "4px 10px", fontSize: 11 }}
            type="submit"
            disabled={creatingWt || !wtBranch.trim() || !wtPath.trim()}
          >
            {creatingWt ? "Creating..." : "Create & Open Tab"}
          </button>
          <button
            className="btn"
            type="button"
            style={{ padding: "4px 8px", fontSize: 11 }}
            onClick={() => setAddingWt(false)}
          >
            Cancel
          </button>
        </form>
      )}
    </div>
  );
};
