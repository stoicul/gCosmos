import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Activity,
  AlertTriangle,
  Archive,
  ArrowDownToLine,
  ArrowUpFromLine,
  CloudDownload,
  Command,
  Compass,
  FileDiff as FileDiffIcon,
  FolderOpen,
  GitBranch,
  GitCommitHorizontal,
  GitMerge,
  History,
  Layers,
  LayoutGrid,
  Plus,
  RefreshCw,
  RotateCcw,
  Search,
  Settings,
  ShieldCheck,
  Sparkles,
  Tag,
  Trash2,
  Wand2,
} from "lucide-react";
import { AmbientEffectOverlay } from "./components/AmbientEffectOverlay";
import { BrandLogo } from "./components/BrandLogo";
import { ArchaeologyStudio } from "./features/archaeology/ArchaeologyStudio";
import { ConflictResolver } from "./features/conflicts/ConflictResolver";
import { ConstellationGraph } from "./features/constellation/ConstellationGraph";
import { DiffViewer } from "./features/diff/DiffViewer";
import { CommandTape } from "./features/diagnostics/CommandTape";
import { GitDoctorModal } from "./features/diagnostics/GitDoctorModal";
import { MultiRepoExposeModal } from "./features/expose/MultiRepoExposeModal";
import { CommandPalette, type PaletteAction } from "./features/palette/CommandPalette";
import { ProjectTabBar } from "./features/projects/ProjectTabBar";
import { ProjectsSidebar } from "./features/projects/ProjectsSidebar";
import { PrTabView } from "./features/prs/PrTabView";
import { RebaseStudio } from "./features/rebase/RebaseStudio";
import { CloneInitModal } from "./features/repo/CloneInitModal";
import { SettingsModal } from "./features/settings/SettingsModal";
import {
  AMBIENT_EFFECT_MODES,
  buildThemeCssVars,
  normalizeProjectKey,
  resolveEffectiveAppearance,
} from "./features/settings/themes";
import { StagingWorkbench } from "./features/staging/StagingWorkbench";
import { TimeMachineModal } from "./features/timemachine/TimeMachineModal";
import { OrbitStudio } from "./features/worktrees/OrbitStudio";
import {
  abortActiveOperation,
  addWorktree,
  applySmartAbsorb,
  applyStash,
  assignFileToLane,
  batchFetchRepos,
  captureSnapshot,
  checkoutBranch,
  cherryPickCommit,
  cloneRepo,
  commitChanges,
  commitLane,
  continueActiveOperation,
  createBranch,
  createStash,
  createTag,
  deleteBranch,
  deleteStagingLane,
  deleteTag,
  discardFile,
  dropStash,
  dryRunMerge,
  executeRebasePlan,
  fetchForgePrs,
  fetchRemote,
  getCommitDetail,
  getCommitFileDiff,
  getImageDiff,
  getPrDetail,
  getPrFileDiff,
  getWorkingFileDiff,
  initRepo,
  listWorktrees,
  loadAppSettings,
  mergeBranch,
  openExternalApp,
  openRepoObservatory,
  pullCurrent,
  pushCurrent,
  removeWorktree,
  resolveConflictFile,
  restoreSnapshot,
  revertCommit,
  runGitDoctor,
  scanWorkspaceRepos,
  setWindowAppearance,
  stageAllSafe,
  stageFiles,
  stageHunk,
  stageLines,
  unstageAll,
  unstageFiles,
  upsertStagingLane,
} from "./bridge/gcosmosBridge";
import type { MutationResult, ProjectTabRef, WorkingTreeFile, ZoomOrbit } from "./bridge/types";
import { DEFAULT_APP_SETTINGS, useAppStore } from "./stores/appStore";

const IMAGE_EXTS = new Set(["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "ico"]);

function isImagePath(path: string): boolean {
  const ext = path.split(".").pop()?.toLowerCase() ?? "";
  return IMAGE_EXTS.has(ext);
}

export function App() {
  const {
    workspacePath,
    repoInput,
    workspaceRepos,
    summary,
    layout,
    macroCapsules,
    workingTree,
    stashes,
    lanes,
    snapshots,
    activeOperation,
    conflictedFiles,
    settings,
    settingsOpen,
    activeProjectRoot,
    prsByProject,
    activeTabByProject,
    activeView,
    zoomOrbit,
    expandedCapsuleIds,
    searchQuery,
    diffViewMode,
    zenDiff,
    selectedCommitOid,
    commitDetail,
    commitFileDiff,
    selectedWorkingFile,
    activeWorkingDiff,
    activeImageDiff,
    dryRunPreview,
    ghostTargetOid,
    doctorReport,
    doctorOpen,
    timeMachineOpen,
    exposeOpen,
    commandPaletteOpen,
    cloneInitOpen,
    tapeExpanded,
    commandEvents,
    toast,
    loading,
    error,
    setRepoInput,
    setWorkspaceRepos,
    setActiveView,
    setZoomOrbit,
    toggleCapsuleExpanded,
    setSearchQuery,
    setDiffViewMode,
    toggleZenDiff,
    setObservatoryData,
    setLanes,
    setSnapshots,
    hydrateSettings,
    applyAmbientMode,
    setSettingsOpen,
    toggleSidebarCollapsed,
    setActiveProjectRoot,
    setProjectWorktrees,
    setProjectPrs,
    setProjectPrLoading,
    setProjectPrError,
    setActiveProjectTab,
    setActivePrDetail,
    setActivePrFileDiff,
    setPrDetailLoading,
    selectCommit,
    setCommitDetail,
    setCommitFileDiff,
    selectWorkingFile,
    setActiveWorkingDiff,
    setActiveImageDiff,
    setDryRunPreview,
    setGhostTargetOid,
    setDoctorReport,
    setDoctorOpen,
    setTimeMachineOpen,
    setExposeOpen,
    setCommandPaletteOpen,
    setCloneInitOpen,
    toggleTape,
    appendCommandEvent,
    showToast,
    setLoading,
    setError,
  } = useAppStore();

  const [activityPulse, setActivityPulse] = useState(0);

  const [baseRef, setBaseRef] = useState("HEAD");
  const [headRef, setHeadRef] = useState("HEAD");
  const [newBranchOpen, setNewBranchOpen] = useState(false);
  const [newBranchName, setNewBranchName] = useState("");
  const [newTagOpen, setNewTagOpen] = useState(false);
  const [newTagName, setNewTagName] = useState("");
  const [newStashOpen, setNewStashOpen] = useState(false);
  const [newStashMsg, setNewStashMsg] = useState("");

  const dragSourceRef = useRef<{ refLabel: string; oid: string } | null>(null);
  const ghostDebounceRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const selectedRow = useMemo(
    () => layout?.rows.find((r) => r.commit.oid === selectedCommitOid) ?? null,
    [layout, selectedCommitOid]
  );

  const filteredRows = useMemo(() => {
    const rows = layout?.rows ?? [];
    const q = searchQuery.trim().toLowerCase();
    if (!q) return rows;
    return rows.filter(
      (r) =>
        r.commit.summary.toLowerCase().includes(q) ||
        r.commit.authorName.toLowerCase().includes(q) ||
        r.commit.shortOid.toLowerCase().includes(q) ||
        r.commit.refs.some((refName) => refName.toLowerCase().includes(q))
    );
  }, [layout, searchQuery]);

  const loadWorkingDiff = useCallback(
    async (repoPath: string, file: WorkingTreeFile | null) => {
      if (!file) {
        setActiveWorkingDiff(null);
        setActiveImageDiff(null);
        return;
      }
      try {
        if (isImagePath(file.path)) {
          const img = await getImageDiff(repoPath, file.path, file.staged);
          setActiveImageDiff(img);
          setActiveWorkingDiff(null);
        } else {
          setActiveImageDiff(null);
          const res = await getWorkingFileDiff(
            repoPath,
            file.path,
            file.staged,
            file.status === "untracked"
          );
          setActiveWorkingDiff(res.diff, res.commandEvent);
        }
      } catch (err) {
        setError(String(err));
      }
    },
    [setActiveImageDiff, setActiveWorkingDiff, setError]
  );

  const loadRepo = useCallback(
    async (targetPath: string, commitLimitOverride?: number) => {
      setLoading(true);
      setError(null);
      setActivityPulse((p) => p + 1);
      try {
        const limit = commitLimitOverride ?? useAppStore.getState().settings.commitLimit ?? 300;
        const payload = await openRepoObservatory(targetPath, limit);
        setObservatoryData(
          payload.summary,
          payload.layout,
          payload.macroCapsules,
          payload.workingTree,
          payload.stashes,
          payload.lanes,
          payload.snapshots,
          payload.activeOperation,
          payload.conflictedFiles,
          payload.commandEvents
        );
        setRepoInput(payload.summary.rootPath);
        const headBranch = payload.summary.headRef ?? "HEAD";
        const secondBranch =
          payload.summary.localBranches.find((b) => b.name !== headBranch)?.name ??
          headBranch;
        setBaseRef(headBranch);
        setHeadRef(secondBranch);

        const currentSelected = useAppStore.getState().selectedWorkingFile;
        const matchingFile =
          currentSelected &&
          payload.workingTree.find(
            (f) => f.path === currentSelected.path && f.staged === currentSelected.staged
          )
            ? currentSelected
            : payload.workingTree[0] ?? null;
        selectWorkingFile(matchingFile);
        void loadWorkingDiff(payload.summary.rootPath, matchingFile);
      } catch (err) {
        setError(String(err));
      } finally {
        setLoading(false);
      }
    },
    [loadWorkingDiff, selectWorkingFile, setError, setLoading, setObservatoryData, setRepoInput]
  );

  const refreshProjectWorktrees = useCallback(
    async (projectRoot: string) => {
      try {
        const wts = await listWorktrees(projectRoot);
        setProjectWorktrees(projectRoot, wts);
      } catch {
        // non-fatal if git worktree list unavailable
      }
    },
    [setProjectWorktrees]
  );

  const refreshProjectPrs = useCallback(
    async (projectRoot: string) => {
      setProjectPrLoading(projectRoot, true);
      setProjectPrError(projectRoot, null);
      try {
        const prs = await fetchForgePrs(projectRoot);
        setProjectPrs(projectRoot, prs);
      } catch (err) {
        setProjectPrError(projectRoot, String(err));
      } finally {
        setProjectPrLoading(projectRoot, false);
      }
    },
    [setProjectPrError, setProjectPrLoading, setProjectPrs]
  );

  const loadPrWorkspace = useCallback(
    async (projectRoot: string, prNumber: number) => {
      setPrDetailLoading(true);
      setActivePrDetail(null);
      setActivePrFileDiff(null);
      try {
        const detail = await getPrDetail(projectRoot, prNumber);
        setActivePrDetail(detail);
        if (detail.files.length > 0) {
          const diffRes = await getPrFileDiff(projectRoot, prNumber, detail.files[0].path);
          setActivePrFileDiff(diffRes.diff, diffRes.commandEvent);
        }
      } catch (err) {
        setError(String(err));
      } finally {
        setPrDetailLoading(false);
      }
    },
    [setActivePrDetail, setActivePrFileDiff, setError, setPrDetailLoading]
  );

  const selectProjectTab = useCallback(
    (projectRoot: string, tab: ProjectTabRef) => {
      setActiveProjectRoot(projectRoot);
      setActiveProjectTab(projectRoot, tab);
      if (tab.kind === "main") {
        void loadRepo(projectRoot);
      } else if (tab.kind === "worktree") {
        void loadRepo(tab.path);
      } else {
        void loadPrWorkspace(projectRoot, tab.number);
      }
    },
    [loadPrWorkspace, loadRepo, setActiveProjectRoot, setActiveProjectTab]
  );

  const selectProject = useCallback(
    (projectRoot: string) => {
      setActiveProjectRoot(projectRoot);
      const key = normalizeProjectKey(projectRoot);
      const state = useAppStore.getState();
      const savedTab: ProjectTabRef = state.activeTabByProject[key] ?? { kind: "main" };

      if (savedTab.kind === "main") {
        void loadRepo(projectRoot);
      } else if (savedTab.kind === "worktree") {
        void loadRepo(savedTab.path);
      } else {
        void loadRepo(projectRoot);
        void loadPrWorkspace(projectRoot, savedTab.number);
      }

      if (state.settings.autoLoadPrsAndWorktrees) {
        void refreshProjectWorktrees(projectRoot);
        void refreshProjectPrs(projectRoot);
      }
    },
    [
      loadPrWorkspace,
      loadRepo,
      refreshProjectPrs,
      refreshProjectWorktrees,
      setActiveProjectRoot,
    ]
  );

  const rescanWorkspace = useCallback(
    async (customPath?: string, commitLimitOverride?: number) => {
      const targetRoot = customPath ?? useAppStore.getState().workspacePath;
      try {
        const repos = await scanWorkspaceRepos(targetRoot);
        setWorkspaceRepos(repos);
        const currentInput = useAppStore.getState().repoInput;
        const currentRoot = useAppStore.getState().activeProjectRoot;
        const preferred =
          (currentRoot &&
            repos.find((r) => normalizeProjectKey(r.rootPath) === normalizeProjectKey(currentRoot))) ??
          repos.find((r) => normalizeProjectKey(r.rootPath) === normalizeProjectKey(currentInput)) ??
          repos[0];
        if (preferred) {
          setActiveProjectRoot(preferred.rootPath);
          void loadRepo(preferred.rootPath, commitLimitOverride);
          if (useAppStore.getState().settings.autoLoadPrsAndWorktrees) {
            void refreshProjectWorktrees(preferred.rootPath);
            void refreshProjectPrs(preferred.rootPath);
          }
        } else if (currentInput) {
          setActiveProjectRoot(currentInput);
          void loadRepo(currentInput, commitLimitOverride);
        }
      } catch {
        const fallback = useAppStore.getState().repoInput;
        if (fallback) {
          setActiveProjectRoot(fallback);
          void loadRepo(fallback, commitLimitOverride);
        }
      }
    },
    [
      loadRepo,
      refreshProjectPrs,
      refreshProjectWorktrees,
      setActiveProjectRoot,
      setWorkspaceRepos,
    ]
  );

  const runMutation = useCallback(
    async (
      fn: () => Promise<MutationResult>,
      refreshWorkspace = false
    ): Promise<boolean> => {
      if (!summary) return false;
      setLoading(true);
      setError(null);
      try {
        const res = await fn();
        appendCommandEvent(res.commandEvent);
        showToast("success", res.summary);
        await loadRepo(summary.rootPath);
        if (refreshWorkspace) {
          scanWorkspaceRepos(workspacePath).then(setWorkspaceRepos).catch(() => {});
        }
        return true;
      } catch (err) {
        const msg = String(err);
        setError(msg);
        showToast("error", msg);
        await loadRepo(summary.rootPath).catch(() => {});
        return false;
      } finally {
        setLoading(false);
      }
    },
    [appendCommandEvent, loadRepo, setError, setLoading, setWorkspaceRepos, showToast, summary, workspacePath]
  );

  const refreshDoctor = useCallback(
    async (repoPath?: string) => {
      try {
        const report = await runGitDoctor(repoPath);
        setDoctorReport(report);
      } catch (err) {
        setError(String(err));
      }
    },
    [setDoctorReport, setError]
  );

  useEffect(() => {
    void loadAppSettings(DEFAULT_APP_SETTINGS)
      .then((loaded) => {
        hydrateSettings(loaded);
        void setWindowAppearance(1.0, loaded.backdropEffect).catch(() => {});
        void rescanWorkspace(loaded.workspacePath, loaded.commitLimit);
      })
      .catch(() => {
        void rescanWorkspace(workspacePath);
      });
  }, []);

  useEffect(() => {
    if (!settings.autoFetchMinutes || settings.autoFetchMinutes <= 0) return;
    const ms = settings.autoFetchMinutes * 60_000;
    const timer = window.setInterval(() => {
      const repos = useAppStore.getState().workspaceRepos;
      if (repos.length === 0) return;
      void batchFetchRepos(repos.map((r) => r.rootPath)).catch(() => {});
    }, ms);
    return () => window.clearInterval(timer);
  }, [settings.autoFetchMinutes]);

  useEffect(() => {
    if (!summary || !selectedCommitOid) return;
    let cancelled = false;
    getCommitDetail(summary.rootPath, selectedCommitOid)
      .then((res) => {
        if (!cancelled) {
          setCommitDetail(res.detail, res.commandEvent);
        }
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [summary?.rootPath, selectedCommitOid]);

  useEffect(() => {
    if (!toast) return;
    const t = setTimeout(() => useAppStore.setState({ toast: null }), 3500);
    return () => clearTimeout(t);
  }, [toast]);

  // Global shortcuts: Ctrl+, Settings, Ctrl+B Sidebar, Ctrl+K Palette, Ctrl+Shift+Z Zen Diff, Ctrl+Shift+T Time Machine, Ctrl+Shift+O Exposé, 1..6 views
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.ctrlKey && e.key === ",") {
        e.preventDefault();
        setSettingsOpen(!useAppStore.getState().settingsOpen);
        return;
      }
      if (e.ctrlKey && !e.shiftKey && !e.altKey && e.key.toLowerCase() === "b") {
        e.preventDefault();
        toggleSidebarCollapsed();
        return;
      }
      if (e.ctrlKey && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setCommandPaletteOpen(!useAppStore.getState().commandPaletteOpen);
        return;
      }
      if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === "z") {
        e.preventDefault();
        toggleZenDiff();
        return;
      }
      if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === "t") {
        e.preventDefault();
        setTimeMachineOpen(!useAppStore.getState().timeMachineOpen);
        return;
      }
      if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === "o") {
        e.preventDefault();
        setExposeOpen(!useAppStore.getState().exposeOpen);
        return;
      }
      if (e.key === "Escape") {
        if (useAppStore.getState().settingsOpen) setSettingsOpen(false);
        if (useAppStore.getState().commandPaletteOpen) setCommandPaletteOpen(false);
      }
      const target = e.target as HTMLElement | null;
      const typing =
        target?.tagName === "INPUT" ||
        target?.tagName === "TEXTAREA" ||
        target?.tagName === "SELECT" ||
        target?.isContentEditable;
      if (!typing && !e.ctrlKey && !e.altKey) {
        if (e.key === "1") setActiveView("constellation");
        if (e.key === "2") setActiveView("staging");
        if (e.key === "3") setActiveView("conflicts");
        if (e.key === "4") setActiveView("rebase");
        if (e.key === "5") setActiveView("orbit");
        if (e.key === "6") setActiveView("explore");
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [
    setActiveView,
    setCommandPaletteOpen,
    setExposeOpen,
    setSettingsOpen,
    setTimeMachineOpen,
    toggleSidebarCollapsed,
    toggleZenDiff,
  ]);

  const handleGhostHover = useCallback(
    (targetOid: string, targetRef: string) => {
      if (!summary || !dragSourceRef.current) return;
      if (dragSourceRef.current.oid === targetOid) return;
      if (ghostTargetOid === targetOid) return;

      setGhostTargetOid(targetOid);
      if (ghostDebounceRef.current) {
        clearTimeout(ghostDebounceRef.current);
      }
      const sourceRef = dragSourceRef.current.refLabel;
      ghostDebounceRef.current = setTimeout(() => {
        void dryRunMerge(summary.rootPath, targetRef, sourceRef)
          .then((res) => setDryRunPreview(res.preview, res.commandEvent))
          .catch(() => {});
      }, 150);
    },
    [ghostTargetOid, setDryRunPreview, setGhostTargetOid, summary]
  );

  const clearGhostDrag = useCallback(() => {
    if (ghostDebounceRef.current) {
      clearTimeout(ghostDebounceRef.current);
      ghostDebounceRef.current = null;
    }
    dragSourceRef.current = null;
    setGhostTargetOid(null);
  }, [setGhostTargetOid]);

  const handleGhostDrop = useCallback(
    (targetOid: string, targetRef: string) => {
      const src = dragSourceRef.current;
      clearGhostDrag();
      if (!summary || !src || src.oid === targetOid) return;
      void runMutation(async () => {
        if (summary.headRef !== targetRef && summary.localBranches.some((b) => b.name === targetRef)) {
          await checkoutBranch(summary.rootPath, targetRef);
        }
        return mergeBranch(summary.rootPath, src.refLabel);
      });
    },
    [clearGhostDrag, runMutation, summary]
  );

  const paletteActions = useMemo<PaletteAction[]>(() => {
    const list: PaletteAction[] = [
      { id: "v-1", label: "View: Constellation Graph", category: "View", shortcut: "1", run: () => setActiveView("constellation") },
      { id: "v-2", label: "View: Staging & Smart Buckets", category: "View", shortcut: "2", run: () => setActiveView("staging") },
      { id: "v-3", label: "View: Block-Lego Conflict Resolver", category: "View", shortcut: "3", run: () => setActiveView("conflicts") },
      { id: "v-4", label: "View: Visual Rebase & Smart Absorb", category: "View", shortcut: "4", run: () => setActiveView("rebase") },
      { id: "v-5", label: "View: Worktree Orbit, Stacks & LFS", category: "View", shortcut: "5", run: () => setActiveView("orbit") },
      { id: "v-6", label: "View: Bisect Detective & Archaeology", category: "View", shortcut: "6", run: () => setActiveView("explore") },
      { id: "expose", label: "Open Multi-Repo Exposé", category: "Workspace", shortcut: "Ctrl+Shift+O", run: () => setExposeOpen(true) },
      { id: "tm", label: "Open Visual Time Machine", category: "Safety", shortcut: "Ctrl+Shift+T", run: () => setTimeMachineOpen(true) },
      { id: "zen", label: "Toggle Zen Diff Zoom", category: "View", shortcut: "Ctrl+Shift+Z", run: () => toggleZenDiff() },
      { id: "orbit-macro", label: "Constellation Orbit: Macro (Feature Capsules)", category: "Orbit", run: () => setZoomOrbit("macro") },
      { id: "orbit-std", label: "Constellation Orbit: Standard Rails", category: "Orbit", run: () => setZoomOrbit("standard") },
      { id: "orbit-micro", label: "Constellation Orbit: Micro (Metadata Cards)", category: "Orbit", run: () => setZoomOrbit("micro") },
      {
        id: "settings",
        label: "Open Settings (Git, Themes, Transparency & Modes)",
        category: "Settings",
        shortcut: "Ctrl+,",
        run: () => setSettingsOpen(true, "appearance"),
      },
      ...AMBIENT_EFFECT_MODES.filter((m) => m.id !== "none").flatMap((mode) => [
        {
          id: `ambient-effect-${mode.id}`,
          label:
            settings.ambientEffect === mode.id
              ? `Ambient Mode (${mode.shortLabel}): Turn Off`
              : `Ambient Mode (${mode.shortLabel}): Turn On`,
          category: "Settings",
          run: () =>
            applyAmbientMode(settings.ambientEffect === mode.id ? "none" : mode.id, false),
        },
        ...(mode.preset
          ? [
              {
                id: `ambient-preset-${mode.id}`,
                label:
                  settings.ambientEffect === mode.id &&
                  settings.theme === mode.preset.themeId
                    ? `Full ${mode.shortLabel} Theme Preset: Reset to Standard`
                    : `Full ${mode.shortLabel} Theme Preset: Apply`,
                category: "Settings",
                run: () =>
                  applyAmbientMode(
                    settings.ambientEffect === mode.id &&
                      settings.theme === mode.preset?.themeId
                      ? "none"
                      : mode.id,
                    true
                  ),
              },
            ]
          : []),
      ]),
      {
        id: "project-theme",
        label: "Customize Active Project Theme & Colors",
        category: "Settings",
        run: () => setSettingsOpen(true, "projects", activeProjectRoot),
      },
      { id: "clone", label: "Clone URL or Initialize Repository", category: "Repo", run: () => setCloneInitOpen(true) },
      {
        id: "doctor",
        label: "Open Git Doctor Diagnostics",
        category: "Tools",
        run: () => {
          setDoctorOpen(true);
          void refreshDoctor(summary?.rootPath);
        },
      },
    ];

    if (activeProjectRoot) {
      list.push({
        id: "refresh-prs-wts",
        label: "Refresh Open PRs & Worktrees for Active Project",
        category: "Project",
        run: () => {
          void refreshProjectWorktrees(activeProjectRoot);
          void refreshProjectPrs(activeProjectRoot);
        },
      });
    }

    if (summary) {
      list.push(
        {
          id: "checkpoint",
          label: "Save Time Machine Checkpoint Now",
          category: "Safety",
          run: () =>
            void captureSnapshot(summary.rootPath, "Manual checkpoint").then(() => {
              showToast("success", "Saved Time Machine checkpoint");
              void loadRepo(summary.rootPath);
            }),
        },
        { id: "fetch", label: "Fetch All Remotes (Prune)", category: "Sync", run: () => void runMutation(() => fetchRemote(summary.rootPath, null)) },
        { id: "pull", label: "Pull Current Branch", category: "Sync", run: () => void runMutation(() => pullCurrent(summary.rootPath, settings.defaultPullRebase)) },
        { id: "push", label: "Push Current Branch", category: "Sync", run: () => void runMutation(() => pushCurrent(summary.rootPath, false)) },
        { id: "stage-safe", label: "Stage All Safe (Skip Quarantine)", category: "Staging", run: () => void runMutation(() => stageAllSafe(summary.rootPath)) },
        { id: "unstage-all", label: "Unstage All Changes", category: "Staging", run: () => void runMutation(() => unstageAll(summary.rootPath)) }
      );
      for (const b of summary.localBranches) {
        if (!b.isHead) {
          list.push({
            id: `co-${b.name}`,
            label: `Checkout branch: ${b.name}`,
            category: "Checkout",
            run: () => void runMutation(() => checkoutBranch(summary.rootPath, b.name)),
          });
        }
      }
    }
    return list;
  }, [
    activeProjectRoot,
    applyAmbientMode,
    loadRepo,
    refreshDoctor,
    refreshProjectPrs,
    refreshProjectWorktrees,
    runMutation,
    setActiveView,
    setCloneInitOpen,
    setDoctorOpen,
    setExposeOpen,
    setSettingsOpen,
    setTimeMachineOpen,
    setZoomOrbit,
    settings.ambientEffect,
    settings.defaultPullRebase,
    settings.theme,
    showToast,
    summary,
    toggleZenDiff,
  ]);

  const handleDryRun = async () => {
    if (!summary) return;
    setLoading(true);
    try {
      const res = await dryRunMerge(summary.rootPath, baseRef, headRef);
      setDryRunPreview(res.preview, res.commandEvent);
    } catch (err) {
      setError(String(err));
    } finally {
      setLoading(false);
    }
  };

  const activeKey = activeProjectRoot ? normalizeProjectKey(activeProjectRoot) : null;
  const currentProjectTab: ProjectTabRef = activeKey
    ? activeTabByProject[activeKey] ?? { kind: "main" }
    : { kind: "main" };
  const activeWorktreePath =
    currentProjectTab.kind === "worktree" ? currentProjectTab.path : null;
  const activePrList = activeKey ? prsByProject[activeKey] ?? [] : [];
  const activePrSummary =
    currentProjectTab.kind === "pr"
      ? activePrList.find((p) => p.number === currentProjectTab.number) ?? null
      : null;

  const effectiveAppearance = useMemo(
    () => resolveEffectiveAppearance(settings, activeProjectRoot, activeWorktreePath),
    [settings, activeProjectRoot, activeWorktreePath]
  );

  const isTranslucent =
    settings.backdropEffect !== "none" ||
    effectiveAppearance.surfaceOpacity < 0.99 ||
    settings.translucentChrome;

  useEffect(() => {
    document.documentElement.classList.toggle("translucent-window", isTranslucent);
    document.documentElement.classList.toggle(
      "theme-light",
      Boolean(effectiveAppearance.theme.isLight)
    );
  }, [isTranslucent, effectiveAppearance.theme.isLight]);

  const themeCssVars = useMemo(
    () => ({
      ...buildThemeCssVars(effectiveAppearance, settings.translucentChrome),
      "--mono-font-size": `${settings.monoFontSize}px`,
    }) as React.CSSProperties,
    [effectiveAppearance, settings.translucentChrome, settings.monoFontSize]
  );

  return (
    <div
      className={`app-shell ${isTranslucent ? "translucent-window" : ""} ${
        settings.translucentChrome ? "translucent-chrome" : ""
      } ${effectiveAppearance.theme.isLight ? "theme-light" : ""} ${
        effectiveAppearance.isWinter ? "theme-winter" : ""
      }`}
      style={themeCssVars}
    >
      {/* Top Toolbar */}
      <header className="topbar">
        <div className="brand-group">
          <BrandLogo size={28} />
          <div>
            <div className="brand-title">gCosmos</div>
            <div className="brand-subtitle">Visual Git Observatory</div>
          </div>
        </div>

        <div className="mode-tabs">
          <button
            className={`mode-tab ${activeView === "constellation" ? "active" : ""}`}
            onClick={() => {
              if (currentProjectTab.kind === "pr" && activeProjectRoot) {
                selectProjectTab(activeProjectRoot, { kind: "main" });
              }
              setActiveView("constellation");
            }}
          >
            <Activity size={13} /> Constellation
          </button>
          <button
            className={`mode-tab ${activeView === "staging" ? "active" : ""}`}
            onClick={() => {
              if (currentProjectTab.kind === "pr" && activeProjectRoot) {
                selectProjectTab(activeProjectRoot, { kind: "main" });
              }
              setActiveView("staging");
            }}
          >
            <GitCommitHorizontal size={13} /> Staging
            {workingTree.length > 0 && <span className="badge badge-coral">{workingTree.length}</span>}
          </button>
          <button
            className={`mode-tab ${activeView === "conflicts" ? "active" : ""}`}
            onClick={() => {
              if (currentProjectTab.kind === "pr" && activeProjectRoot) {
                selectProjectTab(activeProjectRoot, { kind: "main" });
              }
              setActiveView("conflicts");
            }}
          >
            <AlertTriangle size={13} /> Conflicts
            {conflictedFiles.length > 0 && <span className="badge badge-rose">{conflictedFiles.length}</span>}
          </button>
          <button
            className={`mode-tab ${activeView === "rebase" ? "active" : ""}`}
            onClick={() => {
              if (currentProjectTab.kind === "pr" && activeProjectRoot) {
                selectProjectTab(activeProjectRoot, { kind: "main" });
              }
              setActiveView("rebase");
            }}
          >
            <Wand2 size={13} /> Rebase
          </button>
          <button
            className={`mode-tab ${activeView === "orbit" ? "active" : ""}`}
            onClick={() => {
              if (currentProjectTab.kind === "pr" && activeProjectRoot) {
                selectProjectTab(activeProjectRoot, { kind: "main" });
              }
              setActiveView("orbit");
            }}
          >
            <Layers size={13} /> Orbit
          </button>
          <button
            className={`mode-tab ${activeView === "explore" ? "active" : ""}`}
            onClick={() => {
              if (currentProjectTab.kind === "pr" && activeProjectRoot) {
                selectProjectTab(activeProjectRoot, { kind: "main" });
              }
              setActiveView("explore");
            }}
          >
            <Compass size={13} /> Explore
          </button>
        </div>

        <form
          className="repo-bar"
          style={{ maxWidth: 300 }}
          onSubmit={(e) => {
            e.preventDefault();
            selectProject(repoInput);
          }}
        >
          <input
            className="repo-input"
            value={repoInput}
            onChange={(e) => setRepoInput(e.target.value)}
            placeholder="Local repository path..."
          />
          <button className="btn btn-primary" type="submit" disabled={loading}>
            <FolderOpen size={14} />
          </button>
          <button
            className="btn"
            type="button"
            onClick={() => summary && void loadRepo(summary.rootPath)}
            disabled={!summary || loading}
            title="Refresh"
          >
            <RefreshCw size={14} />
          </button>
        </form>

        <div style={{ display: "flex", alignItems: "center", gap: 5 }}>
          <button className="btn" disabled={!summary || loading} onClick={() => summary && void runMutation(() => fetchRemote(summary.rootPath, null))} title="Fetch">
            <CloudDownload size={14} />
          </button>
          <button
            className="btn"
            disabled={!summary || loading}
            onClick={() => summary && void runMutation(() => pullCurrent(summary.rootPath, settings.defaultPullRebase))}
            title={settings.defaultPullRebase ? "Pull (--rebase)" : "Pull"}
          >
            <ArrowDownToLine size={14} />
          </button>
          <button className="btn" disabled={!summary || loading} onClick={() => summary && void runMutation(() => pushCurrent(summary.rootPath, false))} title="Push">
            <ArrowUpFromLine size={14} />
          </button>
          <button className="btn" onClick={() => setExposeOpen(true)} title="Multi-Repo Exposé (Ctrl+Shift+O)">
            <LayoutGrid size={14} color="#38BDF8" />
          </button>
          <button className="btn" onClick={() => setTimeMachineOpen(true)} title="Time Machine (Ctrl+Shift+T)">
            <History size={14} color="#A855F7" />
          </button>
          <button className="btn" onClick={() => setCloneInitOpen(true)} title="Clone / Init">
            <Plus size={14} />
          </button>
          <button className="btn" onClick={() => setCommandPaletteOpen(true)} title="Command Palette (Ctrl+K)">
            <Command size={14} />
          </button>
          <button
            className="btn"
            onClick={() => {
              setDoctorOpen(true);
              void refreshDoctor(summary?.rootPath);
            }}
            title="Git Doctor"
          >
            <ShieldCheck size={14} color="#34D399" />
          </button>
          <button
            className="btn"
            onClick={() => setSettingsOpen(true, "appearance")}
            title="Settings (Git, Themes, Transparency & Winter) (Ctrl+,)"
          >
            <Settings size={14} color="var(--accent-coral)" />
          </button>
        </div>
      </header>

      {activeOperation !== "none" && activeView !== "conflicts" && (
        <div className="op-banner">
          <span>
            <strong>{activeOperation.toUpperCase()} IN PROGRESS</strong> · {conflictedFiles.length} conflicted file(s)
          </span>
          <button className="btn btn-primary" style={{ padding: "3px 10px", fontSize: 11 }} onClick={() => setActiveView("conflicts")}>
            Open Block-Lego Resolver
          </button>
        </div>
      )}

      {error && (
        <div className="error-banner" style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
          <span>{error}</span>
          <button className="btn" style={{ padding: "2px 8px", fontSize: 11 }} onClick={() => setError(null)}>
            Dismiss
          </button>
        </div>
      )}

      {toast && (
        <div className={`toast toast-${toast.kind}`}>
          <span>{toast.message}</span>
        </div>
      )}

      <div className="workspace-frame">
        {!zenDiff && (
          <ProjectsSidebar
            onSelectProject={selectProject}
            onSelectTab={selectProjectTab}
            onRescanWorkspace={() => void rescanWorkspace()}
          />
        )}

        <div className="project-column">
          <div
            className="project-ambient-glow"
            style={{ "--ambient-color": effectiveAppearance.accentPrimary } as React.CSSProperties}
          />

          {!zenDiff && (
            <ProjectTabBar
              onSelectTab={selectProjectTab}
              onRefreshPrs={(root) => void refreshProjectPrs(root)}
              onCreateWorktree={async (root, branch, wtPath) => {
                try {
                  const res = await addWorktree(root, wtPath, branch, true, null);
                  appendCommandEvent(res.commandEvent);
                  showToast("success", res.summary);
                  await refreshProjectWorktrees(root);
                  selectProjectTab(root, { kind: "worktree", path: wtPath });
                  return true;
                } catch (err) {
                  setError(String(err));
                  showToast("error", String(err));
                  return false;
                }
              }}
              onRemoveWorktree={(root, wtPath) => {
                void removeWorktree(root, wtPath, false)
                  .then(async (res) => {
                    appendCommandEvent(res.commandEvent);
                    showToast("success", res.summary);
                    await refreshProjectWorktrees(root);
                    if (
                      currentProjectTab.kind === "worktree" &&
                      normalizeProjectKey(currentProjectTab.path) === normalizeProjectKey(wtPath)
                    ) {
                      selectProjectTab(root, { kind: "main" });
                    }
                  })
                  .catch((err) => {
                    setError(String(err));
                    showToast("error", String(err));
                  });
              }}
              onOpenTerminal={(targetPath) =>
                void openExternalApp(targetPath, settings.preferredTerminal)
                  .then((msg) => showToast("info", msg))
                  .catch((err) => setError(String(err)))
              }
            />
          )}

          {currentProjectTab.kind === "pr" && activeProjectRoot ? (
            <PrTabView
              projectRoot={activeProjectRoot}
              prSummary={activePrSummary}
              onRefreshPr={(prNum) => void loadPrWorkspace(activeProjectRoot, prNum)}
              onAfterCheckout={async () => {
                selectProjectTab(activeProjectRoot, { kind: "main" });
              }}
              onAfterWorktreeCreated={async (wtPath) => {
                await refreshProjectWorktrees(activeProjectRoot);
                selectProjectTab(activeProjectRoot, { kind: "worktree", path: wtPath });
              }}
            />
          ) : (
            <>
              {activeView === "staging" && (
        <StagingWorkbench
          workingTree={workingTree}
          lanes={lanes}
          selectedFile={selectedWorkingFile}
          activeDiff={activeWorkingDiff}
          activeImage={activeImageDiff}
          diffViewMode={diffViewMode}
          zenDiff={zenDiff}
          loading={loading}
          onSelectFile={(file) => {
            selectWorkingFile(file);
            if (summary) void loadWorkingDiff(summary.rootPath, file);
          }}
          onStageFile={(path) => summary && void runMutation(() => stageFiles(summary.rootPath, [path]))}
          onUnstageFile={(path) => summary && void runMutation(() => unstageFiles(summary.rootPath, [path]))}
          onStageAllSafe={() => summary && void runMutation(() => stageAllSafe(summary.rootPath))}
          onUnstageAll={() => summary && void runMutation(() => unstageAll(summary.rootPath))}
          onDiscardFile={(file) =>
            summary && void runMutation(() => discardFile(summary.rootPath, file.path, file.status === "untracked"))
          }
          onStageHunk={(hunkIdx) =>
            summary &&
            selectedWorkingFile &&
            void runMutation(() =>
              stageHunk(summary.rootPath, selectedWorkingFile.path, selectedWorkingFile.staged, hunkIdx, selectedWorkingFile.staged)
            )
          }
          onStageLines={(hunkIdx, indices) =>
            summary &&
            selectedWorkingFile &&
            void runMutation(() =>
              stageLines(summary.rootPath, selectedWorkingFile.path, selectedWorkingFile.staged, hunkIdx, indices, selectedWorkingFile.staged)
            )
          }
          onCommit={(msg, body, amend) => runMutation(() => commitChanges(summary!.rootPath, msg, body || null, amend))}
          onAssignFileToLane={async (laneId, filePath) => {
            if (!summary) return;
            setLanes(await assignFileToLane(summary.rootPath, laneId, filePath));
          }}
          onUpsertLane={async (lane) => {
            if (!summary) return;
            setLanes(await upsertStagingLane(summary.rootPath, lane));
          }}
          onDeleteLane={async (laneId) => {
            if (!summary) return;
            setLanes(await deleteStagingLane(summary.rootPath, laneId));
          }}
          onCommitLane={(laneId, msg) => runMutation(() => commitLane(summary!.rootPath, laneId, msg, null))}
          onModeChange={setDiffViewMode}
          onToggleZen={toggleZenDiff}
        />
      )}

      {activeView === "conflicts" && summary && (
        <ConflictResolver
          repoPath={summary.rootPath}
          activeOperation={activeOperation}
          conflictedFiles={conflictedFiles}
          loading={loading}
          onResolveFile={(fp, text) => runMutation(() => resolveConflictFile(summary.rootPath, fp, text))}
          onContinueOp={() => runMutation(() => continueActiveOperation(summary.rootPath))}
          onAbortOp={() => runMutation(() => abortActiveOperation(summary.rootPath))}
          onError={setError}
        />
      )}

      {activeView === "rebase" && summary && (
        <RebaseStudio
          repoPath={summary.rootPath}
          loading={loading}
          onExecuteRebase={(onto, items) => runMutation(() => executeRebasePlan(summary.rootPath, onto, items))}
          onApplyAbsorb={(sugs) => runMutation(() => applySmartAbsorb(summary.rootPath, sugs))}
          onError={setError}
        />
      )}

      {activeView === "orbit" && summary && (
        <OrbitStudio
          repoPath={summary.rootPath}
          loading={loading}
          preferredTerminal={settings.preferredTerminal}
          onSwitchRepo={(p) => {
            setActiveView("constellation");
            if (activeProjectRoot && normalizeProjectKey(p) !== normalizeProjectKey(activeProjectRoot)) {
              selectProjectTab(activeProjectRoot, { kind: "worktree", path: p });
            } else {
              void loadRepo(p);
            }
          }}
          onWorktreesChanged={(wts) => {
            if (activeProjectRoot) setProjectWorktrees(activeProjectRoot, wts);
          }}
          onAfterMutation={async (msg) => {
            showToast("success", msg);
            await loadRepo(summary.rootPath);
            if (activeProjectRoot) await refreshProjectWorktrees(activeProjectRoot);
          }}
          onToast={(msg) => showToast("info", msg)}
          onError={setError}
        />
      )}

      {activeView === "explore" && summary && (
        <ArchaeologyStudio
          repoPath={summary.rootPath}
          loading={loading}
          onAfterMutation={async (msg) => {
            showToast("success", msg);
            await loadRepo(summary.rootPath);
          }}
          onError={setError}
        />
      )}

      {activeView === "constellation" && (
        <div className={`main-workspace ${zenDiff ? "zen-inspector" : ""}`}>
          {!zenDiff && (
            <aside className="sidebar">
              <div>
                <div className="section-header">
                  <span>Local Branches ({summary?.localBranches.length ?? 0})</span>
                  <button className="btn-icon" title="New Branch" onClick={() => setNewBranchOpen((v) => !v)}>
                    <Plus size={12} />
                  </button>
                </div>
                {newBranchOpen && summary && (
                  <form
                    style={{ display: "flex", gap: 4, marginBottom: 6 }}
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (!newBranchName.trim()) return;
                      void runMutation(() => createBranch(summary.rootPath, newBranchName.trim(), null, true)).then((ok) => {
                        if (ok) {
                          setNewBranchName("");
                          setNewBranchOpen(false);
                        }
                      });
                    }}
                  >
                    <input
                      className="repo-input"
                      style={{ padding: "4px 6px", fontSize: 11 }}
                      placeholder="feat/new-branch"
                      value={newBranchName}
                      onChange={(e) => setNewBranchName(e.target.value)}
                    />
                    <button className="btn btn-primary" style={{ padding: "4px 8px", fontSize: 11 }} type="submit">
                      Create
                    </button>
                  </form>
                )}
                <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                  {(summary?.localBranches ?? []).map((b) => (
                    <div
                      key={b.fullName}
                      className={`list-item ${b.isHead ? "active" : ""}`}
                      onClick={() => !b.isHead && summary && void runMutation(() => checkoutBranch(summary.rootPath, b.name))}
                    >
                      <span style={{ display: "flex", alignItems: "center", gap: 6, overflow: "hidden", textOverflow: "ellipsis" }}>
                        <GitBranch size={12} /> {b.name}
                      </span>
                      <div style={{ display: "flex", alignItems: "center", gap: 4, flexShrink: 0 }}>
                        {b.isHead ? (
                          <span className="badge badge-coral">HEAD</span>
                        ) : (
                          <>
                            <button
                              className="btn-icon"
                              title={`Merge ${b.name} into HEAD`}
                              onClick={(e) => {
                                e.stopPropagation();
                                summary && void runMutation(() => mergeBranch(summary.rootPath, b.name));
                              }}
                            >
                              <GitMerge size={12} />
                            </button>
                            <button
                              className="btn-icon danger"
                              title={`Delete ${b.name}`}
                              onClick={(e) => {
                                e.stopPropagation();
                                summary && void runMutation(() => deleteBranch(summary.rootPath, b.name, false));
                              }}
                            >
                              <Trash2 size={12} />
                            </button>
                          </>
                        )}
                      </div>
                    </div>
                  ))}
                </div>
              </div>

              <div>
                <div className="section-header">
                  <span>Stashes ({stashes.length})</span>
                  <button className="btn-icon" title="Create Stash" onClick={() => setNewStashOpen((v) => !v)}>
                    <Plus size={12} />
                  </button>
                </div>
                {newStashOpen && summary && (
                  <form
                    style={{ display: "flex", gap: 4, marginBottom: 6 }}
                    onSubmit={(e) => {
                      e.preventDefault();
                      void runMutation(() => createStash(summary.rootPath, newStashMsg.trim() || null, true)).then((ok) => {
                        if (ok) {
                          setNewStashMsg("");
                          setNewStashOpen(false);
                        }
                      });
                    }}
                  >
                    <input
                      className="repo-input"
                      style={{ padding: "4px 6px", fontSize: 11 }}
                      placeholder="Stash message"
                      value={newStashMsg}
                      onChange={(e) => setNewStashMsg(e.target.value)}
                    />
                    <button className="btn btn-primary" style={{ padding: "4px 8px", fontSize: 11 }} type="submit">
                      Stash
                    </button>
                  </form>
                )}
                <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                  {stashes.map((s) => (
                    <div key={s.reference} className="list-item">
                      <span style={{ display: "flex", alignItems: "center", gap: 6, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                        <Archive size={12} /> {s.message}
                      </span>
                      <div style={{ display: "flex", gap: 4, flexShrink: 0 }}>
                        <button className="btn-icon" onClick={() => summary && void runMutation(() => applyStash(summary.rootPath, s.reference, true))}>
                          <RotateCcw size={12} />
                        </button>
                        <button className="btn-icon danger" onClick={() => summary && void runMutation(() => dropStash(summary.rootPath, s.reference))}>
                          <Trash2 size={12} />
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              </div>

              <div>
                <div className="section-header">
                  <span>Tags ({summary?.tags.length ?? 0})</span>
                  <button className="btn-icon" title="Tag selected commit" onClick={() => setNewTagOpen((v) => !v)}>
                    <Plus size={12} />
                  </button>
                </div>
                {newTagOpen && summary && (
                  <form
                    style={{ display: "flex", gap: 4, marginBottom: 6 }}
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (!newTagName.trim()) return;
                      void runMutation(() => createTag(summary.rootPath, newTagName.trim(), selectedCommitOid, null)).then((ok) => {
                        if (ok) {
                          setNewTagName("");
                          setNewTagOpen(false);
                        }
                      });
                    }}
                  >
                    <input
                      className="repo-input"
                      style={{ padding: "4px 6px", fontSize: 11 }}
                      placeholder="v0.2.0"
                      value={newTagName}
                      onChange={(e) => setNewTagName(e.target.value)}
                    />
                    <button className="btn btn-primary" style={{ padding: "4px 8px", fontSize: 11 }} type="submit">
                      Tag
                    </button>
                  </form>
                )}
                <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                  {(summary?.tags ?? []).slice(0, 14).map((t) => (
                    <div key={t.name} className="list-item">
                      <span style={{ display: "flex", alignItems: "center", gap: 6 }}>
                        <Tag size={12} /> {t.name}
                      </span>
                      <button className="btn-icon danger" onClick={() => summary && void runMutation(() => deleteTag(summary.rootPath, t.name))}>
                        <Trash2 size={12} />
                      </button>
                    </div>
                  ))}
                </div>
              </div>
            </aside>
          )}

          {!zenDiff && (
            <main className="canvas-pane">
              <div className="canvas-toolbar">
                <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                  <Activity size={14} color="#FB923C" />
                  <strong>Constellation</strong>
                  <div className="mode-tabs" style={{ padding: 1 }}>
                    {(["macro", "standard", "micro"] as ZoomOrbit[]).map((orbit) => (
                      <button
                        key={orbit}
                        className={`mode-tab ${zoomOrbit === orbit ? "active" : ""}`}
                        style={{ padding: "3px 8px", fontSize: 11, textTransform: "capitalize" }}
                        onClick={() => setZoomOrbit(orbit)}
                      >
                        {orbit}
                      </button>
                    ))}
                  </div>
                  {layout && (
                    <span className="badge badge-violet">
                      {filteredRows.length} commits · {layout.maxLanes} lanes
                    </span>
                  )}
                </div>

                <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
                  <Search size={13} color="#64748B" />
                  <input
                    className="repo-input"
                    style={{ width: 190, padding: "4px 8px", fontSize: 11 }}
                    placeholder="Filter commits..."
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                  />
                </div>
              </div>

              {ghostTargetOid && dryRunPreview && (
                <div className="ghost-hud">
                  <Sparkles size={14} color="#A855F7" />
                  <span>
                    Ghost Preview ({dryRunPreview.headRef.slice(0, 12)} →{" "}
                    {dryRunPreview.baseRef.slice(0, 12)}):
                  </span>
                  {dryRunPreview.outcome.kind === "cleanMerge" && (
                    <span className="badge badge-emerald">
                      Clean Merge ({dryRunPreview.durationMs}ms) — Release to Merge
                    </span>
                  )}
                  {dryRunPreview.outcome.kind === "conflicts" && (
                    <span className="badge badge-rose">
                      {dryRunPreview.outcome.conflictedPaths.length} Conflicts (
                      {dryRunPreview.outcome.conflictedPaths.slice(0, 2).join(", ")})
                    </span>
                  )}
                </div>
              )}

              <div className="graph-scroll">
                {layout ? (
                  <ConstellationGraph
                    layout={layout}
                    filteredRows={filteredRows}
                    macroCapsules={macroCapsules}
                    zoomOrbit={zoomOrbit}
                    expandedCapsuleIds={expandedCapsuleIds}
                    isFiltered={searchQuery.trim().length > 0}
                    selectedOid={selectedCommitOid}
                    ghostTargetOid={ghostTargetOid}
                    onSelect={selectCommit}
                    onToggleCapsule={toggleCapsuleExpanded}
                    onDragSourceStart={(refLabel, oid) => {
                      dragSourceRef.current = { refLabel, oid };
                    }}
                    onGhostHover={handleGhostHover}
                    onGhostEnd={clearGhostDrag}
                    onGhostDrop={handleGhostDrop}
                  />
                ) : loading ? (
                  <div style={{ padding: 24, color: "var(--accent-coral)" }}>
                    Loading repository constellation...
                  </div>
                ) : (
                  <div style={{ padding: 24, color: "var(--text-muted)" }}>
                    Open a local repository to render the Living Constellation.
                  </div>
                )}
              </div>
            </main>
          )}

          <aside className="inspector">
            <div>
              <div className="section-header">
                <span>Commit Inspector</span>
                {summary && selectedRow && (
                  <div style={{ display: "flex", gap: 4 }}>
                    <button
                      className="btn"
                      style={{ padding: "2px 7px", fontSize: 11 }}
                      onClick={() => void runMutation(() => cherryPickCommit(summary.rootPath, selectedRow.commit.oid))}
                    >
                      Cherry-pick
                    </button>
                    <button
                      className="btn"
                      style={{ padding: "2px 7px", fontSize: 11 }}
                      onClick={() => void runMutation(() => revertCommit(summary.rootPath, selectedRow.commit.oid))}
                    >
                      Revert
                    </button>
                  </div>
                )}
              </div>

              {selectedRow ? (
                <div className="card" style={{ display: "flex", flexDirection: "column", gap: 6 }}>
                  <div style={{ fontWeight: 700, fontSize: 13 }}>{selectedRow.commit.summary}</div>
                  {commitDetail?.body && (
                    <div style={{ fontSize: 12, color: "var(--text-secondary)", whiteSpace: "pre-wrap" }}>
                      {commitDetail.body}
                    </div>
                  )}
                  <div className="mono" style={{ fontSize: 11, color: "var(--accent-coral)" }}>
                    {selectedRow.commit.oid}
                  </div>
                  <div style={{ fontSize: 11, color: "var(--text-secondary)" }}>
                    {selectedRow.commit.authorName} &lt;{selectedRow.commit.authorEmail}&gt; ·{" "}
                    {new Date(selectedRow.commit.timestampEpoch * 1000).toLocaleString()}
                  </div>

                  {commitDetail && commitDetail.files.length > 0 && (
                    <div style={{ marginTop: 6, borderTop: "1px solid var(--border-subtle)", paddingTop: 6 }}>
                      <div className="section-header" style={{ marginBottom: 4 }}>
                        <span>Changed Files ({commitDetail.files.length})</span>
                      </div>
                      <div style={{ maxHeight: 150, overflowY: "auto", display: "flex", flexDirection: "column", gap: 2 }}>
                        {commitDetail.files.map((f) => (
                          <div
                            key={f.path}
                            className={`list-item ${commitFileDiff?.path === f.path ? "active" : ""}`}
                            onClick={() => {
                              if (!summary) return;
                              void getCommitFileDiff(summary.rootPath, selectedRow.commit.oid, f.path)
                                .then((res) => setCommitFileDiff(res.diff, res.commandEvent))
                                .catch((err) => setError(String(err)));
                            }}
                          >
                            <span className="mono file-label" style={{ display: "flex", alignItems: "center", gap: 5 }}>
                              <FileDiffIcon size={11} />
                              {f.path}
                            </span>
                            <span className="mono" style={{ fontSize: 11, flexShrink: 0 }}>
                              <span style={{ color: "var(--accent-emerald)" }}>+{f.additions}</span>{" "}
                              <span style={{ color: "var(--accent-rose)" }}>-{f.deletions}</span>
                            </span>
                          </div>
                        ))}
                      </div>
                    </div>
                  )}
                </div>
              ) : (
                <div className="card" style={{ color: "var(--text-muted)" }}>
                  Select a commit node to inspect files & diffs.
                </div>
              )}
            </div>

            {commitFileDiff && (
              <div style={{ flex: 1, minHeight: 240, display: "flex", flexDirection: "column" }}>
                <DiffViewer
                  diff={commitFileDiff}
                  mode={diffViewMode}
                  zenDiff={zenDiff}
                  canStage={false}
                  onModeChange={setDiffViewMode}
                  onToggleZen={toggleZenDiff}
                />
              </div>
            )}

            {!zenDiff && (
              <div>
                <div className="section-header">
                  <span>In-Memory Dry-Run Simulator</span>
                  <Sparkles size={12} color="#A855F7" />
                </div>
                <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
                  <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 6 }}>
                    <input className="repo-input" value={baseRef} onChange={(e) => setBaseRef(e.target.value)} placeholder="Base ref" />
                    <input className="repo-input" value={headRef} onChange={(e) => setHeadRef(e.target.value)} placeholder="Merge ref" />
                  </div>
                  <button className="btn btn-primary" onClick={() => void handleDryRun()} disabled={!summary || loading}>
                    <GitMerge size={14} /> Simulate Merge Preview
                  </button>
                  {dryRunPreview && !ghostTargetOid && (
                    <div style={{ padding: 8, borderRadius: 8, background: "var(--bg-obsidian)", border: "1px solid var(--border-subtle)", fontSize: 12 }}>
                      {dryRunPreview.outcome.kind === "cleanMerge" && (
                        <div style={{ color: "var(--accent-emerald)" }}>
                          Clean merge ({dryRunPreview.durationMs}ms) · tree <span className="mono">{dryRunPreview.outcome.treeOid.slice(0, 10)}</span>
                        </div>
                      )}
                      {dryRunPreview.outcome.kind === "conflicts" && (
                        <div style={{ color: "#FDA4AF" }}>
                          {dryRunPreview.outcome.conflictedPaths.length} conflicts ({dryRunPreview.durationMs}ms):{" "}
                          <span className="mono">{dryRunPreview.outcome.conflictedPaths.join(", ")}</span>
                        </div>
                      )}
                      {dryRunPreview.outcome.kind === "unsupported" && <div style={{ color: "var(--accent-amber)" }}>{dryRunPreview.outcome.reason}</div>}
                      {dryRunPreview.outcome.kind === "error" && <div style={{ color: "#FDA4AF" }}>{dryRunPreview.outcome.message}</div>}
                    </div>
                  )}
                </div>
              </div>
            )}
          </aside>
        </div>
      )}
            </>
          )}

          <AmbientEffectOverlay
            effect={effectiveAppearance.ambientEffect}
            intensity={effectiveAppearance.ambientEffectIntensity}
            isBusy={loading}
            activityPulse={activityPulse}
          />
        </div>
      </div>

      <CommandTape events={commandEvents} expanded={tapeExpanded} onToggle={toggleTape} />

      {settingsOpen && (
        <SettingsModal
          onRescanWorkspace={(newPath) => void rescanWorkspace(newPath)}
        />
      )}

      {doctorOpen && (
        <GitDoctorModal report={doctorReport} onClose={() => setDoctorOpen(false)} onRefresh={() => void refreshDoctor(summary?.rootPath)} />
      )}

      {exposeOpen && (
        <MultiRepoExposeModal
          repos={workspaceRepos}
          activeRepoPath={activeProjectRoot ?? summary?.rootPath ?? null}
          onSelectRepo={(p) => selectProject(p)}
          onClose={() => setExposeOpen(false)}
        />
      )}

      {timeMachineOpen && (
        <TimeMachineModal
          snapshots={snapshots}
          loading={loading}
          onClose={() => setTimeMachineOpen(false)}
          onCapture={async (label) => {
            if (!summary) return;
            const snap = await captureSnapshot(summary.rootPath, label);
            setSnapshots([snap, ...snapshots]);
            showToast("success", `Saved snapshot: ${snap.actionLabel}`);
          }}
          onRestore={async (snapshotId) => {
            if (!summary) return;
            await runMutation(() => restoreSnapshot(summary.rootPath, snapshotId));
            setTimeMachineOpen(false);
          }}
        />
      )}

      {commandPaletteOpen && <CommandPalette actions={paletteActions} onClose={() => setCommandPaletteOpen(false)} />}

      {cloneInitOpen && (
        <CloneInitModal
          defaultParentDir={workspacePath}
          loading={loading}
          onClose={() => setCloneInitOpen(false)}
          onClone={async (url, destination) => {
            setLoading(true);
            try {
              const res = await cloneRepo(url, destination);
              appendCommandEvent(res.commandEvent);
              showToast("success", res.summary);
              setCloneInitOpen(false);
              await loadRepo(destination);
              scanWorkspaceRepos(workspacePath).then(setWorkspaceRepos).catch(() => {});
            } catch (err) {
              setError(String(err));
            } finally {
              setLoading(false);
            }
          }}
          onInit={async (path) => {
            setLoading(true);
            try {
              const res = await initRepo(path);
              appendCommandEvent(res.commandEvent);
              showToast("success", res.summary);
              setCloneInitOpen(false);
              await loadRepo(path);
              scanWorkspaceRepos(workspacePath).then(setWorkspaceRepos).catch(() => {});
            } catch (err) {
              setError(String(err));
            } finally {
              setLoading(false);
            }
          }}
        />
      )}
    </div>
  );
}

export default App;
