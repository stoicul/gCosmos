import React, { useEffect, useMemo, useRef, useState } from "react";
import {
  ChevronDown,
  GitBranch,
  GitPullRequest,
  Layers,
  Palette,
  Plus,
  RefreshCw,
  Search,
  Terminal,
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
  const setSettingsOpen = useAppStore((s) => s.setSettingsOpen);

  const [addingWt, setAddingWt] = useState(false);
  const [wtBranch, setWtBranch] = useState("");
  const [wtPath, setWtPath] = useState("");
  const [creatingWt, setCreatingWt] = useState(false);

  const [prMenuOpen, setPrMenuOpen] = useState(false);
  const [prSearch, setPrSearch] = useState("");
  const barRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (activeProjectRoot) {
      setWtPath(`${activeProjectRoot}-wt`);
      setAddingWt(false);
      setPrMenuOpen(false);
    }
  }, [activeProjectRoot]);

  useEffect(() => {
    if (!prMenuOpen) return;
    const onDown = (e: MouseEvent) => {
      if (barRef.current && !barRef.current.contains(e.target as Node)) {
        setPrMenuOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setPrMenuOpen(false);
    };
    window.addEventListener("mousedown", onDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("mousedown", onDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [prMenuOpen]);

  const key = activeProjectRoot ? normalizeProjectKey(activeProjectRoot) : "";
  const allWorktrees = key ? worktreesByProject[key] ?? [] : [];
  const linkedWorktrees = useMemo(
    () => allWorktrees.filter((w) => !w.isMain),
    [allWorktrees]
  );
  const prs = key ? prsByProject[key] ?? [] : [];

  const filteredPrs = useMemo(() => {
    const q = prSearch.trim().toLowerCase();
    if (!q) return prs;
    return prs.filter(
      (pr) =>
        `#${pr.number}`.includes(q) ||
        pr.title.toLowerCase().includes(q) ||
        (pr.author ?? "").toLowerCase().includes(q) ||
        pr.headRef.toLowerCase().includes(q)
    );
  }, [prs, prSearch]);

  if (!activeProjectRoot) return null;

  const projectRepo = workspaceRepos.find(
    (r) => normalizeProjectKey(r.rootPath) === key
  );
  const projectName = projectRepo?.repoName ?? basename(activeProjectRoot);
  const mainWorktree = allWorktrees.find((w) => w.isMain);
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

  const activeWt =
    currentTab.kind === "worktree"
      ? linkedWorktrees.find(
          (w) => normalizeProjectKey(w.path) === normalizeProjectKey(currentTab.path)
        ) ?? null
      : null;

  const activePr =
    currentTab.kind === "pr"
      ? prs.find((p) => p.number === currentTab.number) ?? null
      : null;

  const readyPrs = filteredPrs.filter((p) => !p.isDraft);
  const draftPrs = filteredPrs.filter((p) => p.isDraft);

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
    <div className="project-tabbar-wrap" ref={barRef}>
      <div className="project-tabbar" role="tablist" aria-label="Project context and pull requests">
        <div className="project-tabs-scroll" style={{ overflow: "visible" }}>
          {/* 1. Main Repo Tab */}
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
            <span className="project-tab-chip" title={`Main repository branch: ${mainBranchLabel}`}>
              <GitBranch size={10} /> {mainBranchLabel}
            </span>
          </button>

          {/* 2. Active Worktree or PR Context Chip */}
          {activeWt && (
            <div
              className="project-tab project-tab-worktree active"
              style={{ borderBottomColor: "var(--accent-violet)" }}
              title={activeWt.path}
            >
              <Layers size={11} color="var(--accent-violet)" />
              <span className="project-tab-label">
                WT: {activeWt.branch ?? basename(activeWt.path)}
              </span>
              <button
                className="btn-icon"
                title="Open worktree in terminal"
                onClick={() => onOpenTerminal(activeWt.path)}
              >
                <Terminal size={10} />
              </button>
              <button
                className="btn-icon"
                title="Return to main repository"
                onClick={() => onSelectTab(activeProjectRoot, { kind: "main" })}
              >
                <X size={10} />
              </button>
            </div>
          )}

          {activePr && (
            <div
              className="project-tab project-tab-pr active"
              style={{ borderBottomColor: "#34d399" }}
              title={`PR #${activePr.number}: ${activePr.title}`}
            >
              <span
                className="pr-check-dot"
                style={{ background: checkStatusColor(activePr.checksState) }}
                title={`CI checks: ${activePr.checksState || "unknown"}`}
              />
              <GitPullRequest size={11} color="#34d399" />
              <span className="project-tab-label">
                #{activePr.number} {activePr.title}
              </span>
              <button
                className="btn-icon"
                title="Return to main repository"
                onClick={() => onSelectTab(activeProjectRoot, { kind: "main" })}
              >
                <X size={10} />
              </button>
            </div>
          )}

          {/* 3. Grouped PRs Dropdown */}
          <div className="tabbar-menu-anchor">
            <button
              className={`project-tab ${prMenuOpen || activePr ? "active" : ""}`}
              title="Browse & switch open Pull Requests"
              onClick={() => setPrMenuOpen((v) => !v)}
            >
              <GitPullRequest size={11} color="#34d399" />
              <span>PRs</span>
              <span className="badge badge-emerald">{prLoading ? "…" : prs.length}</span>
              <ChevronDown size={11} />
            </button>

            {prMenuOpen && (
              <div className="tabbar-popover" style={{ width: 380 }}>
                <div className="tabbar-popover-header">
                  <strong>Pull Requests ({prs.length})</strong>
                  <button
                    className="btn"
                    style={{ padding: "2px 7px", fontSize: 11 }}
                    title="Refresh Pull Requests"
                    disabled={prLoading}
                    onClick={() => onRefreshPrs(activeProjectRoot)}
                  >
                    <RefreshCw size={11} className={prLoading ? "spin" : undefined} /> Refresh
                  </button>
                </div>
                <div className="projects-search-wrap" style={{ margin: "0 0 6px" }}>
                  <Search size={11} color="var(--text-muted)" />
                  <input
                    className="projects-search-input"
                    placeholder="Filter by #number, title, author..."
                    value={prSearch}
                    onChange={(e) => setPrSearch(e.target.value)}
                    autoFocus
                  />
                </div>
                <div className="tabbar-popover-list">
                  {filteredPrs.length === 0 ? (
                    <div className="muted-empty">No open pull requests found.</div>
                  ) : (
                    <>
                      {readyPrs.length > 0 && (
                        <div className="tabbar-popover-group">
                          <div className="tabbar-popover-group-title">
                            READY FOR REVIEW ({readyPrs.length})
                          </div>
                          {readyPrs.map((pr) => (
                            <div
                              key={pr.number}
                              className={`tabbar-popover-item ${activePr?.number === pr.number ? "active" : ""}`}
                              onClick={() => {
                                setPrMenuOpen(false);
                                onSelectTab(activeProjectRoot, { kind: "pr", number: pr.number });
                              }}
                            >
                              <span
                                className="pr-check-dot"
                                style={{ background: checkStatusColor(pr.checksState) }}
                              />
                              <div style={{ minWidth: 0, flex: 1 }}>
                                <div className="file-label">
                                  <strong style={{ color: "#34d399" }}>#{pr.number}</strong> {pr.title}
                                </div>
                                <div className="file-label mono" style={{ fontSize: 10, color: "var(--text-muted)" }}>
                                  {pr.headRef}
                                  {pr.author ? ` · @${pr.author}` : ""}
                                </div>
                              </div>
                            </div>
                          ))}
                        </div>
                      )}
                      {draftPrs.length > 0 && (
                        <div className="tabbar-popover-group">
                          <div className="tabbar-popover-group-title">
                            DRAFTS ({draftPrs.length})
                          </div>
                          {draftPrs.map((pr) => (
                            <div
                              key={pr.number}
                              className={`tabbar-popover-item ${activePr?.number === pr.number ? "active" : ""}`}
                              onClick={() => {
                                setPrMenuOpen(false);
                                onSelectTab(activeProjectRoot, { kind: "pr", number: pr.number });
                              }}
                            >
                              <span
                                className="pr-check-dot"
                                style={{ background: checkStatusColor(pr.checksState) }}
                              />
                              <div style={{ minWidth: 0, flex: 1 }}>
                                <div className="file-label">
                                  <strong style={{ color: "#34d399" }}>#{pr.number}</strong> {pr.title}
                                </div>
                                <div className="file-label mono" style={{ fontSize: 10, color: "var(--text-muted)" }}>
                                  {pr.headRef}
                                  {pr.author ? ` · @${pr.author}` : ""}
                                </div>
                              </div>
                            </div>
                          ))}
                        </div>
                      )}
                    </>
                  )}
                </div>
              </div>
            )}
          </div>

        </div>

        <div className="project-tabbar-controls">
          <button
            className={`btn ${addingWt ? "btn-active" : ""}`}
            style={{ padding: "3px 8px", fontSize: 11 }}
            title="New Linked Worktree"
            onClick={() => setAddingWt((v) => !v)}
          >
            <Plus size={11} /> Worktree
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
          <span style={{ fontSize: 11, fontWeight: 600 }}>New Worktree:</span>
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
            {creatingWt ? "Creating..." : "Create & Open"}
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
