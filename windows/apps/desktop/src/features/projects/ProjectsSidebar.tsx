import React, { useEffect, useMemo, useState } from "react";
import {
  Archive,
  ChevronDown,
  ChevronRight,
  FolderGit2,
  FolderPlus,
  FolderTree,
  GitBranch,
  Palette,
  PanelLeftClose,
  PanelLeftOpen,
  Plus,
  RefreshCw,
  RotateCcw,
  Search,
  Trash2,
  X,
} from "lucide-react";
import { pickFolderDialog } from "../../bridge/gcosmosBridge";
import { clickable } from "../../components/a11y";
import type { ProjectTabRef, RepoSummary, WorkspaceFolder } from "../../bridge/types";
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

interface SpaceContextMenuState {
  folder: WorkspaceFolder;
  x: number;
  y: number;
}

const INACTIVE_CUTOFF_DAYS = 20;
const INACTIVE_CUTOFF_MS = INACTIVE_CUTOFF_DAYS * 86_400_000;

function relativeSubfolderHint(repoRoot: string, folderRoot: string): string | null {
  const normRepo = normalizeProjectKey(repoRoot);
  const normFolder = normalizeProjectKey(folderRoot);
  if (!normRepo.startsWith(`${normFolder}/`)) return null;
  const rel = normRepo.slice(normFolder.length + 1);
  const parts = rel.split("/").filter(Boolean);
  if (parts.length <= 1) return null;
  return parts.slice(0, -1).join("/");
}

export const ProjectsSidebar: React.FC<{
  onSelectProject: (rootPath: string) => void;
  onSelectTab: (projectRoot: string, tab: ProjectTabRef) => void;
  onRescanWorkspace: () => Promise<void> | void;
}> = ({ onSelectProject, onRescanWorkspace }) => {
  const workspaceRepos = useAppStore((s) => s.workspaceRepos);
  const reposByFolderId = useAppStore((s) => s.reposByFolderId);
  const activeProjectRoot = useAppStore((s) => s.activeProjectRoot);
  const worktreesByProject = useAppStore((s) => s.worktreesByProject);
  const prsByProject = useAppStore((s) => s.prsByProject);
  const settings = useAppStore((s) => s.settings);
  const activeView = useAppStore((s) => s.activeView);
  const activeTabByProject = useAppStore((s) => s.activeTabByProject);
  const summaryHeadRef = useAppStore((s) => s.summary?.headRef ?? null);
  const showOlderInLive = useAppStore((s) => s.showOlderInLive);
  const setShowOlderInLive = useAppStore((s) => s.setShowOlderInLive);
  const liveActivityByProject = useAppStore((s) => s.liveActivityByProject);
  const liveActivityByWorktree = useAppStore((s) => s.liveActivityByWorktree);

  const toggleSidebarCollapsed = useAppStore((s) => s.toggleSidebarCollapsed);
  const setProjectAppearance = useAppStore((s) => s.setProjectAppearance);
  const addWorkspaceFolder = useAppStore((s) => s.addWorkspaceFolder);
  const removeWorkspaceFolder = useAppStore((s) => s.removeWorkspaceFolder);
  const toggleWorkspaceFolderCollapsed = useAppStore(
    (s) => s.toggleWorkspaceFolderCollapsed
  );
  const updateWorkspaceFolder = useAppStore((s) => s.updateWorkspaceFolder);
  const setSettingsOpen = useAppStore((s) => s.setSettingsOpen);
  const setCloneInitOpen = useAppStore((s) => s.setCloneInitOpen);

  const [filter, setFilter] = useState("");
  const [rescanning, setRescanning] = useState(false);
  const [inactiveCollapsed, setInactiveCollapsed] = useState(true);
  const [ctxMenu, setCtxMenu] = useState<ContextPopoverState | null>(null);
  const [spaceCtxMenu, setSpaceCtxMenu] = useState<SpaceContextMenuState | null>(null);

  useEffect(() => {
    if (!ctxMenu && !spaceCtxMenu) return;
    const onDown = () => {
      setCtxMenu(null);
      setSpaceCtxMenu(null);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setCtxMenu(null);
        setSpaceCtxMenu(null);
      }
    };
    window.addEventListener("mousedown", onDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("mousedown", onDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [ctxMenu, spaceCtxMenu]);

  const matchesFilter = useMemo(() => {
    const q = filter.trim().toLowerCase();
    return (r: RepoSummary) =>
      !q ||
      r.repoName.toLowerCase().includes(q) ||
      (r.headRef ?? "").toLowerCase().includes(q) ||
      r.rootPath.toLowerCase().includes(q);
  }, [filter]);

  const nowMs = Date.now();

  const bestProjectActivityMs = (r: RepoSummary): number => {
    const k = normalizeProjectKey(r.rootPath);
    let best = Math.max(liveActivityByProject[k] ?? 0, (r.lastActivityEpoch ?? 0) * 1000);
    for (const w of worktreesByProject[k] ?? []) {
      const wtMs = Math.max(
        liveActivityByWorktree[normalizeProjectKey(w.path)] ?? 0,
        (w.lastActivityEpoch ?? 0) * 1000
      );
      if (wtMs > best) best = wtMs;
    }
    return best;
  };

  const formatElapsedCompact = (ms: number): string => {
    const diff = Math.max(0, Math.floor((nowMs - ms) / 1000));
    if (diff < 60) return `${diff}s`;
    if (diff < 3600) return `${Math.floor(diff / 60)}m`;
    if (diff < 86400) return `${Math.floor(diff / 3600)}h`;
    return `${Math.floor(diff / 86400)}d`;
  };

  const isRepoLiveNow = (r: RepoSummary) => {
    const best = bestProjectActivityMs(r);
    return best > 0 && nowMs - best <= 180_000;
  };

  const isRepoInactive20d = (r: RepoSummary) => {
    const best = bestProjectActivityMs(r);
    if (best > 0) return nowMs - best > INACTIVE_CUTOFF_MS;
    return r.dirtyCount + r.untrackedCount === 0;
  };

  const isRepoActiveInLive = useMemo(() => {
    const cutoffSec = Math.floor(nowMs / 1000) - 48 * 3600;
    return (r: RepoSummary) => {
      if (showOlderInLive) return true;
      const key = normalizeProjectKey(r.rootPath);
      const pObsSec = Math.floor((liveActivityByProject[key] ?? 0) / 1000);
      if (Math.max(pObsSec, r.lastActivityEpoch ?? 0) >= cutoffSec) return true;
      const wts = worktreesByProject[key] ?? [];
      return wts.some((w) => {
        const obsSec = Math.floor((liveActivityByWorktree[normalizeProjectKey(w.path)] ?? 0) / 1000);
        return Math.max(obsSec, w.lastActivityEpoch ?? 0) >= cutoffSec;
      });
    };
  }, [liveActivityByProject, liveActivityByWorktree, nowMs, showOlderInLive, worktreesByProject]);

  const activeLiveRepoCount = useMemo(
    () => workspaceRepos.filter(isRepoActiveInLive).length,
    [isRepoActiveInLive, workspaceRepos]
  );

  const filteredRepos = useMemo(
    () => workspaceRepos.filter(matchesFilter),
    [matchesFilter, workspaceRepos]
  );

  const handleAddSpace = async () => {
    try {
      const chosen = await pickFolderDialog(settings.workspaceFolders[0]?.path);
      if (!chosen) return;
      addWorkspaceFolder(chosen);
      await handleRescan();
    } catch {
      // Without the system folder dialog the path can still be typed in Settings.
      setSettingsOpen(true, "git");
    }
  };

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
      await onRescanWorkspace();
    } finally {
      setRescanning(false);
    }
  };

  if (settings.sidebarCollapsed) {
    const hasFilterText = filter.trim().length > 0;
    const hideInactiveInLiveRail = activeView === "live" && !showOlderInLive && !hasFilterText;
    const seenRail = new Set<string>();
    const visibleFolderRepos: RepoSummary[] = [];
    for (const folder of settings.workspaceFolders) {
      if (folder.isCollapsed && !hasFilterText) continue;
      for (const repo of reposByFolderId[folder.id] ?? []) {
        if (!matchesFilter(repo)) continue;
        if (hideInactiveInLiveRail ? !isRepoActiveInLive(repo) : isRepoInactive20d(repo)) continue;
        const k = normalizeProjectKey(repo.rootPath);
        if (seenRail.has(k)) continue;
        seenRail.add(k);
        visibleFolderRepos.push(repo);
      }
    }
    const railActive = hideInactiveInLiveRail
      ? [...visibleFolderRepos].sort((a, b) => {
          const aLive = isRepoLiveNow(a) ? 1 : 0;
          const bLive = isRepoLiveNow(b) ? 1 : 0;
          if (aLive !== bLive) return bLive - aLive;
          return bestProjectActivityMs(b) - bestProjectActivityMs(a);
        })
      : visibleFolderRepos;

    const railInactive: RepoSummary[] = [];
    if (!hideInactiveInLiveRail && (!inactiveCollapsed || hasFilterText)) {
      for (const folder of settings.workspaceFolders) {
        for (const repo of reposByFolderId[folder.id] ?? []) {
          if (!matchesFilter(repo) || !isRepoInactive20d(repo)) continue;
          const k = normalizeProjectKey(repo.rootPath);
          if (seenRail.has(k)) continue;
          seenRail.add(k);
          railInactive.push(repo);
        }
      }
      railInactive.sort((a, b) => bestProjectActivityMs(b) - bestProjectActivityMs(a));
    }

    const renderRailBtn = (repo: RepoSummary, inactive: boolean) => {
      const key = normalizeProjectKey(repo.rootPath);
      const isActive = activeKey === key;
      const isLiveRepo = isRepoLiveNow(repo);
      const resolved = resolveEffectiveAppearance(settings, repo.rootPath);
      const prs = prsByProject[key] ?? [];
      const wts = worktreesByProject[key] ?? [];
      return (
        <button
          key={repo.rootPath}
          className={`rail-project-btn ${isActive ? "active" : ""}`}
          title={`${repo.repoName} (${repo.headRef ?? "detached"})${
            isLiveRepo ? " · LIVE" : ""
          }${prs.length > 0 ? ` · ${prs.length} PRs` : ""}${
            wts.length > 1 ? ` · ${wts.length} WTs` : ""
          }${inactive ? " · Inactive (>20d)" : ""}`}
          onClick={() => onSelectProject(repo.rootPath)}
          onContextMenu={(e) => openPopoverFor(e, repo.rootPath, repo.repoName)}
          style={{
            ...(isActive
              ? { borderColor: isLiveRepo ? "var(--accent-emerald)" : resolved.accentPrimary }
              : isLiveRepo
                ? { borderColor: "rgba(52, 211, 153, 0.6)" }
                : {}),
            ...(inactive && !isActive ? { opacity: 0.65 } : {}),
          }}
        >
          <span
            className="project-color-dot"
            style={{ background: isLiveRepo ? "var(--accent-emerald)" : resolved.accentPrimary }}
          />
          <span className="rail-initials">
            {repo.repoName.slice(0, 2).toUpperCase()}
          </span>
        </button>
      );
    };

    return (
      <aside className="projects-sidebar-collapsed" aria-label="Collapsed Projects Rail">
        <button
          className="btn-icon"
          title="Expand Projects Sidebar (Ctrl+B)" aria-label="Expand Projects Sidebar (Ctrl+B)"
          onClick={toggleSidebarCollapsed}
        >
          <PanelLeftOpen size={15} />
        </button>
        <div className="rail-sep" />
        <div className="rail-projects-list">
          {railActive.map((repo) => renderRailBtn(repo, false))}
          {railInactive.length > 0 && (
            <>
              {railActive.length > 0 && <div className="rail-sep" title="Inactive projects (>20 days)" />}
              {railInactive.map((repo) => renderRailBtn(repo, true))}
            </>
          )}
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
          <button className="btn-icon" title="Close" onClick={() => setCtxMenu(null)}>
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

  const renderRepoRow = (
    repo: RepoSummary,
    rowKey: string,
    relHint: string | null,
    dimmed = false
  ) => {
    const key = normalizeProjectKey(repo.rootPath);
    const isActive = activeKey === key;
    const isLiveRepo = isRepoLiveNow(repo);
    const resolved = resolveEffectiveAppearance(settings, repo.rootPath);
    const prs = prsByProject[key] ?? [];
    const allWts = worktreesByProject[key] ?? [];
    const wts = allWts.filter((w) => !w.isMain);
    const activeTab = activeTabByProject[key] ?? { kind: "main" as const };
    let displayedBranch = repo.headRef ?? "detached";
    if (isActive) {
      if (activeTab.kind === "worktree") {
        const matchWt = allWts.find(
          (w) => normalizeProjectKey(w.path) === normalizeProjectKey(activeTab.path)
        );
        displayedBranch = matchWt?.branch ?? summaryHeadRef ?? displayedBranch;
      } else if (activeTab.kind === "main") {
        displayedBranch = summaryHeadRef ?? displayedBranch;
      }
    } else if (activeView === "live" && wts.length > 0) {
      const mainEpoch = allWts.find((w) => w.isMain)?.lastActivityEpoch ?? 0;
      const hottestLinked = [...wts].sort(
        (a, b) => (b.lastActivityEpoch ?? 0) - (a.lastActivityEpoch ?? 0)
      )[0];
      if (
        hottestLinked?.branch &&
        ((hottestLinked.lastActivityEpoch ?? 0) >= mainEpoch ||
          (liveActivityByWorktree[normalizeProjectKey(hottestLinked.path)] ?? 0) > 0)
      ) {
        displayedBranch = hottestLinked.branch;
      }
    }
    const actMs = bestProjectActivityMs(repo);

    return (
      <div key={rowKey} className="project-group">
        <div
          className={`project-row ${isActive ? "active" : ""} ${isLiveRepo ? "live-lit" : ""}`}
          {...clickable(() => onSelectProject(repo.rootPath))}
          aria-current={isActive || undefined}
          onContextMenu={(e) => {
            setSpaceCtxMenu(null);
            openPopoverFor(e, repo.rootPath, repo.repoName);
          }}
          title={`${repo.rootPath}\nRight-click to customize colors & theme`}
          style={{
            ...(isActive ? { borderColor: isLiveRepo ? "var(--accent-emerald)" : resolved.accentPrimary } : {}),
            ...(dimmed && !isActive ? { opacity: 0.82 } : {}),
          }}
        >
          <div className="project-row-top">
            <span
              className="project-color-dot"
              style={{ background: isLiveRepo ? "var(--accent-emerald)" : resolved.accentPrimary }}
              title={isLiveRepo ? "Live activity detected" : "Project accent"}
            />
            <span className="project-row-name">{repo.repoName}</span>
            {relHint && (
              <span className="project-subfolder-hint" title={repo.rootPath}>
                {relHint}
              </span>
            )}
            {isLiveRepo ? (
              <span
                className="badge badge-emerald"
                style={{ fontSize: 9, padding: "1px 5px" }}
                title="Active within the last 3 minutes"
              >
                LIVE
              </span>
            ) : actMs > 0 ? (
              <span
                className="mono"
                style={{ fontSize: 9.5, color: "var(--text-muted)" }}
                title={`Last activity: ${new Date(actMs).toLocaleString()}`}
              >
                {formatElapsedCompact(actMs)}
              </span>
            ) : null}
            <div className="project-row-actions">
              <button
                className="btn-icon"
                title="Customize Project Theme & Colors" aria-label="Customize Project Theme & Colors"
                onClick={(e) => {
                  e.stopPropagation();
                  setSpaceCtxMenu(null);
                  openPopoverFor(e, repo.rootPath, repo.repoName);
                }}
              >
                <Palette
                  size={11}
                  color={resolved.hasProjectOverride ? resolved.accentPrimary : undefined}
                />
              </button>
            </div>
          </div>
          <div className="project-row-meta">
            <span className="project-branch-pill" title={`Current branch: ${displayedBranch}`}>
              <GitBranch size={10} /> {displayedBranch}
            </span>
            {repo.dirtyCount > 0 && (
              <span
                className="project-mini-pill warn"
                title={`${repo.dirtyCount} uncommitted changes`}
              >
                {repo.dirtyCount}M
              </span>
            )}
            {prs.length > 0 && (
              <span
                className="project-mini-pill pr"
                title={`${prs.length} open PR(s)`}
              >
                PR {prs.length}
              </span>
            )}
            {wts.length > 0 && (
              <span
                className="project-mini-pill wt"
                title={`${wts.length} linked worktree(s)`}
              >
                WT {wts.length}
              </span>
            )}
          </div>
        </div>
      </div>
    );
  };

  const hasFilter = filter.trim().length > 0;
  const hideInactiveInLive = activeView === "live" && !showOlderInLive && !hasFilter;
  const inactiveEntries: Array<{ repo: RepoSummary; hint: string | null }> = [];
  if (!hideInactiveInLive) {
    const seenInactive = new Set<string>();
    for (const folder of settings.workspaceFolders) {
      const folderMatching = (reposByFolderId[folder.id] ?? []).filter(matchesFilter);
      for (const repo of folderMatching) {
        if (!isRepoInactive20d(repo)) continue;
        const k = normalizeProjectKey(repo.rootPath);
        if (seenInactive.has(k)) continue;
        seenInactive.add(k);
        const sub = relativeSubfolderHint(repo.rootPath, folder.path);
        const hint =
          settings.workspaceFolders.length > 1
            ? sub
              ? `${folder.name}/${sub}`
              : folder.name
            : sub;
        inactiveEntries.push({ repo, hint });
      }
    }
    inactiveEntries.sort((a, b) => bestProjectActivityMs(b.repo) - bestProjectActivityMs(a.repo));
  }
  const isInactiveOpen = hasFilter || !inactiveCollapsed;

  return (
    <aside className="projects-sidebar" aria-label="Projects">
      <div className="projects-sidebar-header">
        <div
          style={{ display: "flex", alignItems: "center", gap: 6 }}
          title="Workspace Spaces & Repositories"
        >
          <FolderGit2 size={14} color="var(--accent-coral)" />
          <span className="projects-sidebar-title">Projects ({workspaceRepos.length})</span>
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 2 }}>
          <button
            className="btn-icon"
            title="Add Space / Workspace Folder" aria-label="Add Space / Workspace Folder"
            onClick={() => void handleAddSpace()}
          >
            <FolderPlus size={13} />
          </button>
          <button
            className="btn-icon"
            title="Clone or Initialize Repo" aria-label="Clone or Initialize Repo"
            onClick={() => setCloneInitOpen(true)}
          >
            <Plus size={13} />
          </button>
          <button
            className="btn-icon"
            title="Rescan Workspace" aria-label="Rescan Workspace"
            disabled={rescanning}
            onClick={() => void handleRescan()}
          >
            <RefreshCw size={12} className={rescanning ? "spin" : undefined} />
          </button>
          <button
            className="btn-icon"
            title="Collapse Projects Sidebar (Ctrl+B)" aria-label="Collapse Projects Sidebar (Ctrl+B)"
            onClick={toggleSidebarCollapsed}
          >
            <PanelLeftClose size={14} />
          </button>
        </div>
      </div>

      <div className="projects-search-wrap" title="Filter projects by name, branch, or path">
        <Search size={12} color="var(--text-muted)" />
        <input
          className="projects-search-input"
          aria-label="Filter projects"
          placeholder="Filter projects..."
          value={filter}
          onChange={(e) => setFilter(e.target.value)}
        />
      </div>

      {activeView === "live" && (
        <div
          style={{
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            padding: "0 10px 7px",
            fontSize: 10.5,
            color: "var(--text-muted)",
          }}
        >
          <span>
            {showOlderInLive
              ? `All repos (${workspaceRepos.length})`
              : `Active ≤ 2d (${activeLiveRepoCount})`}
          </span>
          <button
            type="button"
            className={`chip-btn ${showOlderInLive ? "active" : ""}`}
            style={{ padding: "2px 7px", fontSize: 10 }}
            onClick={() => setShowOlderInLive(!showOlderInLive)}
            title="Show projects untouched for more than 2 days"
          >
            {showOlderInLive
              ? "Hide >2d"
              : workspaceRepos.length - activeLiveRepoCount > 0
                ? `+${workspaceRepos.length - activeLiveRepoCount} older`
                : "Show >2d"}
          </button>
        </div>
      )}

      <div className="projects-list">
        {settings.workspaceFolders.map((folder) => {
          const allFolderRepos = reposByFolderId[folder.id] ?? [];
          const rawFolderRepos = allFolderRepos.filter(matchesFilter);
          const activeFolderRepos = hideInactiveInLive
            ? rawFolderRepos
            : rawFolderRepos.filter((r) => !isRepoInactive20d(r));
          const totalActiveInFolder = allFolderRepos.filter((r) => !isRepoInactive20d(r)).length;
          const totalInactiveInFolder = allFolderRepos.length - totalActiveInFolder;

          const folderRepos = hideInactiveInLive
            ? activeFolderRepos.filter(isRepoActiveInLive).sort((a, b) => {
                const aLive = isRepoLiveNow(a) ? 1 : 0;
                const bLive = isRepoLiveNow(b) ? 1 : 0;
                if (aLive !== bLive) return bLive - aLive;
                return bestProjectActivityMs(b) - bestProjectActivityMs(a);
              })
            : activeFolderRepos;
          if ((hasFilter || hideInactiveInLive) && folderRepos.length === 0) {
            return null;
          }
          const isOpen = hasFilter || !folder.isCollapsed;
          const isSpaceLive = folderRepos.some(isRepoLiveNow);

          return (
            <div key={folder.id} className="space-group">
              <div
                className={`space-group-header ${isSpaceLive ? "live-lit" : ""}`}
                {...clickable(() => toggleWorkspaceFolderCollapsed(folder.id))}
                aria-expanded={isOpen}
                onContextMenu={(e) => {
                  e.preventDefault();
                  e.stopPropagation();
                  setCtxMenu(null);
                  setSpaceCtxMenu({
                    folder,
                    x: Math.max(8, Math.min(e.clientX, window.innerWidth - 260)),
                    y: Math.max(8, Math.min(e.clientY, window.innerHeight - 250)),
                  });
                }}
                title={`${folder.path} (depth ${folder.maxDepth})${
                  totalInactiveInFolder > 0
                    ? `\n${totalActiveInFolder} active · ${totalInactiveInFolder} in Inactive (>20d)`
                    : ""
                }\nRight-click to configure or remove Space`}
              >
                <div className="space-group-title-wrap">
                  {isOpen ? <ChevronDown size={12} /> : <ChevronRight size={12} />}
                  <FolderTree size={12} color={isSpaceLive ? "var(--accent-emerald)" : "var(--accent-coral)"} />
                  <span className="space-group-name" style={isSpaceLive ? { color: "var(--accent-emerald)" } : undefined}>
                    {folder.name}
                  </span>
                </div>
                <div style={{ display: "flex", alignItems: "center", gap: 5 }}>
                  {isSpaceLive && (
                    <span
                      className="pr-check-dot"
                      style={{ background: "var(--accent-emerald)" }}
                      title="Space has live activity"
                    />
                  )}
                  <span className="space-group-count">
                    {totalActiveInFolder}
                  </span>
                </div>
              </div>

              {isOpen && (
                <div className="space-group-items">
                  {folderRepos.length === 0 ? (
                    <div className="muted-empty" style={{ paddingLeft: 18, fontSize: 11 }}>
                      {allFolderRepos.length === 0
                        ? `No repositories found (depth ${folder.maxDepth})`
                        : `All ${allFolderRepos.length} repositories moved to Inactive (>20d)`}
                    </div>
                  ) : (
                    folderRepos.map((repo) =>
                      renderRepoRow(
                        repo,
                        `${folder.id}:${repo.rootPath}`,
                        relativeSubfolderHint(repo.rootPath, folder.path)
                      )
                    )
                  )}
                </div>
              )}
            </div>
          );
        })}

        {inactiveEntries.length > 0 && (
          <div className="space-group">
            <div
              className="space-group-header"
              {...clickable(() => setInactiveCollapsed((v) => !v))}
              aria-expanded={isInactiveOpen}
              title={`Projects with no updates in over ${INACTIVE_CUTOFF_DAYS} days — click to ${
                isInactiveOpen ? "collapse" : "expand"
              }`}
            >
              <div className="space-group-title-wrap">
                {isInactiveOpen ? <ChevronDown size={12} /> : <ChevronRight size={12} />}
                <Archive size={12} color="var(--text-muted)" />
                <span className="space-group-name" style={{ color: "var(--text-muted)" }}>
                  Inactive
                </span>
              </div>
              <div style={{ display: "flex", alignItems: "center", gap: 5 }}>
                <span
                  className="mono"
                  style={{ fontSize: 9.5, color: "var(--text-muted)" }}
                  title={`Updates older than ${INACTIVE_CUTOFF_DAYS} days`}
                >
                  &gt;{INACTIVE_CUTOFF_DAYS}d
                </span>
                <span className="space-group-count">{inactiveEntries.length}</span>
              </div>
            </div>

            {isInactiveOpen && (
              <div className="space-group-items">
                {inactiveEntries.map(({ repo, hint }) =>
                  renderRepoRow(repo, `inactive:${repo.rootPath}`, hint, true)
                )}
              </div>
            )}
          </div>
        )}

        {filteredRepos.length === 0 && (
          <div className="muted-empty">
            {hasFilter
              ? `No project matches "${filter.trim()}".`
              : "No repositories found yet. Add a folder with the button above, or clone one with +."}
          </div>
        )}
      </div>

      {spaceCtxMenu && (
        <div
          className="project-ctx-menu"
          style={{ left: spaceCtxMenu.x, top: spaceCtxMenu.y, width: 245 }}
          onMouseDown={(e) => e.stopPropagation()}
          onClick={(e) => e.stopPropagation()}
        >
          <div className="project-ctx-header">
            <div style={{ display: "flex", alignItems: "center", gap: 6, minWidth: 0 }}>
              <FolderTree size={13} color="var(--accent-coral)" />
              <strong style={{ fontSize: 12, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                {spaceCtxMenu.folder.name}
              </strong>
            </div>
            <button className="btn-icon" title="Close" onClick={() => setSpaceCtxMenu(null)}>
              <X size={12} />
            </button>
          </div>
          <div className="mono" style={{ fontSize: 10.5, color: "var(--text-muted)", wordBreak: "break-all" }}>
            {spaceCtxMenu.folder.path}
          </div>
          <div className="ctx-section-label">Scan Depth (Subfolder Levels)</div>
          <div style={{ display: "flex", gap: 4 }}>
            {[1, 2, 3, 4, 5].map((depth) => (
              <button
                key={depth}
                className={`chip-btn ${spaceCtxMenu.folder.maxDepth === depth ? "active" : ""}`}
                style={{ flex: 1 }}
                onClick={() => {
                  const id = spaceCtxMenu.folder.id;
                  updateWorkspaceFolder(id, { maxDepth: depth });
                  setSpaceCtxMenu((prev) =>
                    prev ? { ...prev, folder: { ...prev.folder, maxDepth: depth } } : null
                  );
                  void handleRescan();
                }}
              >
                {depth}
              </button>
            ))}
          </div>
          <div style={{ display: "flex", justifyContent: "space-between", gap: 6, marginTop: 4 }}>
            <button
              className="btn"
              style={{ padding: "4px 8px", fontSize: 11 }}
              onClick={() => {
                setSpaceCtxMenu(null);
                setSettingsOpen(true, "git");
              }}
            >
              Manage Spaces...
            </button>
            <button
              className="btn"
              style={{ padding: "4px 8px", fontSize: 11, color: "var(--accent-rose)" }}
              disabled={settings.workspaceFolders.length <= 1}
              onClick={() => {
                removeWorkspaceFolder(spaceCtxMenu.folder.id);
                setSpaceCtxMenu(null);
              }}
            >
              <Trash2 size={11} /> Remove
            </button>
          </div>
        </div>
      )}

      {ctxMenu && renderContextPopover()}
    </aside>
  );
};
