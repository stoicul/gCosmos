import React, { useEffect, useMemo, useState } from "react";
import {
  FolderGit2,
  GitBranch,
  GitPullRequest,
  Layers,
  Palette,
  PanelLeftClose,
  PanelLeftOpen,
  Plus,
  RefreshCw,
  RotateCcw,
  Search,
  X,
} from "lucide-react";
import type { ProjectTabRef } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";
import {
  ACCENT_SWATCHES,
  AMBIENT_EFFECT_MODES,
  THEME_PRESETS,
  normalizeProjectKey,
  resolveEffectiveAppearance,
} from "../settings/themes";

interface ContextPopoverState {
  repoRoot: string;
  repoName: string;
  x: number;
  y: number;
}

export const ProjectsSidebar: React.FC<{
  onSelectProject: (rootPath: string) => void;
  onSelectTab: (projectRoot: string, tab: ProjectTabRef) => void;
  onRescanWorkspace: () => void;
}> = ({ onSelectProject, onSelectTab, onRescanWorkspace }) => {
  const workspaceRepos = useAppStore((s) => s.workspaceRepos);
  const activeProjectRoot = useAppStore((s) => s.activeProjectRoot);
  const worktreesByProject = useAppStore((s) => s.worktreesByProject);
  const prsByProject = useAppStore((s) => s.prsByProject);
  const activeTabByProject = useAppStore((s) => s.activeTabByProject);
  const settings = useAppStore((s) => s.settings);

  const toggleSidebarCollapsed = useAppStore((s) => s.toggleSidebarCollapsed);
  const setProjectAppearance = useAppStore((s) => s.setProjectAppearance);
  const setSettingsOpen = useAppStore((s) => s.setSettingsOpen);
  const setCloneInitOpen = useAppStore((s) => s.setCloneInitOpen);

  const [filter, setFilter] = useState("");
  const [rescanning, setRescanning] = useState(false);
  const [ctxMenu, setCtxMenu] = useState<ContextPopoverState | null>(null);

  useEffect(() => {
    if (!ctxMenu) return;
    const onDown = () => setCtxMenu(null);
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setCtxMenu(null);
    };
    window.addEventListener("mousedown", onDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("mousedown", onDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [ctxMenu]);

  const filteredRepos = useMemo(() => {
    const q = filter.trim().toLowerCase();
    if (!q) return workspaceRepos;
    return workspaceRepos.filter(
      (r) =>
        r.repoName.toLowerCase().includes(q) ||
        (r.headRef ?? "").toLowerCase().includes(q) ||
        r.rootPath.toLowerCase().includes(q)
    );
  }, [filter, workspaceRepos]);

  const activeKey = activeProjectRoot ? normalizeProjectKey(activeProjectRoot) : null;

  const openPopoverFor = (
    e: React.MouseEvent,
    repoRoot: string,
    repoName: string
  ) => {
    e.preventDefault();
    e.stopPropagation();
    const x = Math.min(e.clientX, window.innerWidth - 295);
    const y = Math.min(e.clientY, window.innerHeight - 430);
    setCtxMenu({
      repoRoot,
      repoName,
      x: Math.max(8, x),
      y: Math.max(8, y),
    });
  };

  const handleRescan = async () => {
    setRescanning(true);
    try {
      await Promise.resolve(onRescanWorkspace());
    } finally {
      setRescanning(false);
    }
  };

  if (settings.sidebarCollapsed) {
    return (
      <aside className="projects-sidebar-collapsed" aria-label="Collapsed Projects Rail">
        <button
          className="btn-icon"
          title="Expand Projects Sidebar (Ctrl+B)"
          onClick={toggleSidebarCollapsed}
        >
          <PanelLeftOpen size={15} />
        </button>
        <div className="rail-sep" />
        <div className="rail-projects-list">
          {workspaceRepos.map((repo) => {
            const key = normalizeProjectKey(repo.rootPath);
            const isActive = activeKey === key;
            const resolved = resolveEffectiveAppearance(settings, repo.rootPath);
            const prs = prsByProject[key] ?? [];
            const wts = worktreesByProject[key] ?? [];
            return (
              <button
                key={repo.rootPath}
                className={`rail-project-btn ${isActive ? "active" : ""}`}
                title={`${repo.repoName} (${repo.headRef ?? "detached"})${
                  prs.length > 0 ? ` · ${prs.length} PRs` : ""
                }${wts.length > 1 ? ` · ${wts.length} WTs` : ""}`}
                onClick={() => onSelectProject(repo.rootPath)}
                onContextMenu={(e) => openPopoverFor(e, repo.rootPath, repo.repoName)}
                style={
                  isActive
                    ? ({ borderColor: resolved.accentPrimary } as React.CSSProperties)
                    : undefined
                }
              >
                <span
                  className="project-color-dot"
                  style={{ background: resolved.accentPrimary }}
                />
                <span className="rail-initials">
                  {repo.repoName.slice(0, 2).toUpperCase()}
                </span>
              </button>
            );
          })}
        </div>
        {ctxMenu && renderContextPopover()}
      </aside>
    );
  }

  function renderContextPopover() {
    if (!ctxMenu) return null;
    const key = normalizeProjectKey(ctxMenu.repoRoot);
    const override = settings.projectAppearances[key];
    const resolved = resolveEffectiveAppearance(settings, ctxMenu.repoRoot);

    return (
      <div
        className="project-ctx-menu"
        style={{ left: ctxMenu.x, top: ctxMenu.y }}
        onMouseDown={(e) => e.stopPropagation()}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="project-ctx-header">
          <div style={{ display: "flex", alignItems: "center", gap: 6, minWidth: 0 }}>
            <Palette size={13} color={resolved.accentPrimary} />
            <strong style={{ fontSize: 12, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
              {ctxMenu.repoName} Theme
            </strong>
          </div>
          <button className="btn-icon" onClick={() => setCtxMenu(null)}>
            <X size={12} />
          </button>
        </div>

        <div className="ctx-section-label">Color Theme (This Project)</div>
        <div className="theme-swatch-picker">
          <button
            className={`theme-swatch-pill ${!override?.themeId ? "selected" : ""}`}
            onClick={() => setProjectAppearance(ctxMenu.repoRoot, { themeId: null })}
          >
            <span>App Default</span>
          </button>
          {THEME_PRESETS.map((t) => (
            <button
              key={t.id}
              className={`theme-swatch-pill ${override?.themeId === t.id ? "selected" : ""}`}
              title={t.label}
              onClick={() => setProjectAppearance(ctxMenu.repoRoot, { themeId: t.id })}
            >
              <span
                className="theme-dot-preview"
                style={{
                  background: t.swatchBg,
                  color: t.swatchFg,
                  borderColor: t.swatchAccent,
                }}
              >
                G
              </span>
              <span>{t.label.replace(" (macOS)", "")}</span>
            </button>
          ))}
        </div>

        <div className="ctx-section-label">Project Accent Color</div>
        <div style={{ display: "flex", alignItems: "center", gap: 5, flexWrap: "wrap" }}>
          <button
            className={`chip-btn ${!override?.accentColor ? "active" : ""}`}
            onClick={() => setProjectAppearance(ctxMenu.repoRoot, { accentColor: null })}
          >
            Default
          </button>
          {ACCENT_SWATCHES.map((sw) => (
            <button
              key={sw.id}
              className={`accent-swatch-btn ${
                override?.accentColor?.toLowerCase() === sw.color.toLowerCase() ? "selected" : ""
              }`}
              title={sw.label}
              style={{ background: sw.color }}
              onClick={() => setProjectAppearance(ctxMenu.repoRoot, { accentColor: sw.color })}
            />
          ))}
        </div>

        <div className="ctx-section-label" style={{ display: "flex", justifyContent: "space-between" }}>
          <span>Project Opacity</span>
          <span className="mono">
            {override?.surfaceOpacity != null
              ? `${Math.round(override.surfaceOpacity * 100)}%`
              : "Global"}
          </span>
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
          <input
            type="range"
            min={45}
            max={100}
            step={2}
            value={Math.round((override?.surfaceOpacity ?? settings.surfaceOpacity) * 100)}
            onChange={(e) =>
              setProjectAppearance(ctxMenu.repoRoot, {
                surfaceOpacity: Number(e.target.value) / 100,
              })
            }
            style={{ flex: 1 }}
          />
          {override?.surfaceOpacity != null && (
            <button
              className="chip-btn"
              title="Reset project opacity"
              onClick={() => setProjectAppearance(ctxMenu.repoRoot, { surfaceOpacity: null })}
            >
              Reset
            </button>
          )}
        </div>

        <div className="ctx-section-label">Ambient Mode</div>
        <div style={{ display: "flex", gap: 4, flexWrap: "wrap" }}>
          <button
            className={`chip-btn ${(override?.ambientEffect ?? null) === null ? "active" : ""}`}
            style={{ flex: 1 }}
            onClick={() => setProjectAppearance(ctxMenu.repoRoot, { ambientEffect: null })}
          >
            Inherit
          </button>
          {AMBIENT_EFFECT_MODES.map((mode) => {
            const selected = (override?.ambientEffect ?? null) === mode.id;
            return (
              <button
                key={mode.id}
                className={`chip-btn ${selected ? "active" : ""}`}
                style={{ flex: 1 }}
                onClick={() =>
                  setProjectAppearance(ctxMenu.repoRoot, { ambientEffect: mode.id })
                }
              >
                {mode.shortLabel}
              </button>
            );
          })}
        </div>

        <div style={{ display: "flex", justifyContent: "space-between", gap: 6, marginTop: 4 }}>
          <button
            className="btn"
            style={{ padding: "4px 8px", fontSize: 11 }}
            onClick={() => {
              setProjectAppearance(ctxMenu.repoRoot, null);
              setCtxMenu(null);
            }}
          >
            <RotateCcw size={11} /> Reset
          </button>
          <button
            className="btn btn-primary"
            style={{ padding: "4px 9px", fontSize: 11 }}
            onClick={() => {
              const root = ctxMenu.repoRoot;
              setCtxMenu(null);
              setSettingsOpen(true, "projects", root);
            }}
          >
            All Project Settings...
          </button>
        </div>
      </div>
    );
  }

  return (
    <aside className="projects-sidebar" aria-label="Projects">
      <div className="projects-sidebar-header">
        <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
          <FolderGit2 size={14} color="var(--accent-coral)" />
          <span className="projects-sidebar-title">Projects ({workspaceRepos.length})</span>
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 2 }}>
          <button
            className="btn-icon"
            title="Clone or Initialize Repo"
            onClick={() => setCloneInitOpen(true)}
          >
            <Plus size={13} />
          </button>
          <button
            className="btn-icon"
            title="Rescan Workspace"
            disabled={rescanning}
            onClick={() => void handleRescan()}
          >
            <RefreshCw size={12} />
          </button>
          <button
            className="btn-icon"
            title="Collapse Projects Sidebar (Ctrl+B)"
            onClick={toggleSidebarCollapsed}
          >
            <PanelLeftClose size={14} />
          </button>
        </div>
      </div>

      <div className="projects-search-wrap">
        <Search size={12} color="var(--text-muted)" />
        <input
          className="projects-search-input"
          placeholder="Filter projects..."
          value={filter}
          onChange={(e) => setFilter(e.target.value)}
        />
      </div>

      <div className="projects-list">
        {filteredRepos.map((repo) => {
          const key = normalizeProjectKey(repo.rootPath);
          const isActive = activeKey === key;
          const resolved = resolveEffectiveAppearance(settings, repo.rootPath);
          const prs = prsByProject[key] ?? [];
          const wts = (worktreesByProject[key] ?? []).filter((w) => !w.isMain);
          const currentTab = activeTabByProject[key] ?? { kind: "main" };

          return (
            <div key={repo.rootPath} className="project-group">
              <div
                className={`project-row ${isActive ? "active" : ""}`}
                onClick={() => onSelectProject(repo.rootPath)}
                onContextMenu={(e) => openPopoverFor(e, repo.rootPath, repo.repoName)}
                title={`${repo.rootPath}\nRight-click to customize colors & theme`}
                style={
                  isActive
                    ? ({
                        borderColor: resolved.accentPrimary,
                      } as React.CSSProperties)
                    : undefined
                }
              >
                <div className="project-row-top">
                  <span
                    className="project-color-dot"
                    style={{ background: resolved.accentPrimary }}
                  />
                  <span className="project-row-name">{repo.repoName}</span>
                  <div className="project-row-actions">
                    <button
                      className="btn-icon"
                      title="Customize Project Theme & Colors"
                      onClick={(e) => openPopoverFor(e, repo.rootPath, repo.repoName)}
                    >
                      <Palette size={11} color={resolved.hasProjectOverride ? resolved.accentPrimary : undefined} />
                    </button>
                  </div>
                </div>
                <div className="project-row-meta">
                  <span className="project-branch-pill">
                    <GitBranch size={10} /> {repo.headRef ?? "detached"}
                  </span>
                  {repo.dirtyCount > 0 && (
                    <span className="project-mini-pill warn" title={`${repo.dirtyCount} uncommitted changes`}>
                      {repo.dirtyCount}M
                    </span>
                  )}
                  {prs.length > 0 && (
                    <span className="project-mini-pill pr" title={`${prs.length} open PR(s)`}>
                      PR {prs.length}
                    </span>
                  )}
                  {wts.length > 0 && (
                    <span className="project-mini-pill wt" title={`${wts.length} linked worktree(s)`}>
                      WT {wts.length}
                    </span>
                  )}
                </div>
              </div>

              {isActive && (wts.length > 0 || prs.length > 0) && (
                <div className="project-subitems">
                  {wts.map((wt) => {
                    const wtSelected =
                      currentTab.kind === "worktree" &&
                      normalizeProjectKey(currentTab.path) === normalizeProjectKey(wt.path);
                    return (
                      <button
                        key={wt.path}
                        className={`project-subitem ${wtSelected ? "active" : ""}`}
                        onClick={() =>
                          onSelectTab(repo.rootPath, { kind: "worktree", path: wt.path })
                        }
                        title={wt.path}
                      >
                        <Layers size={11} color="var(--accent-violet)" />
                        <span className="project-subitem-label">
                          WT: {wt.branch ?? "detached"}
                        </span>
                      </button>
                    );
                  })}
                  {prs.slice(0, 6).map((pr) => {
                    const prSelected =
                      currentTab.kind === "pr" && currentTab.number === pr.number;
                    return (
                      <button
                        key={pr.number}
                        className={`project-subitem ${prSelected ? "active" : ""}`}
                        onClick={() =>
                          onSelectTab(repo.rootPath, { kind: "pr", number: pr.number })
                        }
                        title={`PR #${pr.number}: ${pr.title}`}
                      >
                        <GitPullRequest size={11} color="#34d399" />
                        <span className="project-subitem-label">
                          #{pr.number} {pr.title}
                        </span>
                      </button>
                    );
                  })}
                </div>
              )}
            </div>
          );
        })}
        {filteredRepos.length === 0 && (
          <div className="muted-empty">No repositories match filter.</div>
        )}
      </div>

      {ctxMenu && renderContextPopover()}
    </aside>
  );
};
