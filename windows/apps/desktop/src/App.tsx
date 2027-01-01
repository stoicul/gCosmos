import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { listen } from "@tauri-apps/api/event";
import {
  Activity,
  AlertTriangle,
  Archive,
  ArrowDownCircle,
  ArrowDownToLine,
  ArrowUpFromLine,
  ChevronDown,
  ChevronRight,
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
  PanelRight,
  Plus,
  Radio,
  RefreshCw,
  RotateCcw,
  Search,
  Settings,
  ShieldCheck,
  Sparkles,
  Tag,
  Trash2,
  Wand2,
  X,
} from "lucide-react";
import { clickable } from "./components/a11y";
import { AmbientEffectOverlay } from "./components/AmbientEffectOverlay";
import { BrandLogo } from "./components/BrandLogo";
import { ConfirmDialog, confirmAction, useConfirmStore } from "./components/ConfirmDialog";
import { isModalOpen } from "./components/Modal";
import { ArchaeologyStudio } from "./features/archaeology/ArchaeologyStudio";
import { ConflictResolver } from "./features/conflicts/ConflictResolver";
import { ConstellationCanvas } from "./features/constellation/ConstellationCanvas";
import { ConstellationGraph } from "./features/constellation/ConstellationGraph";
import { DiffViewer } from "./features/diff/DiffViewer";
import { FullFileDiffModal } from "./features/diff/FullFileDiffModal";
import { CommandTape } from "./features/diagnostics/CommandTape";
import { GitDoctorModal } from "./features/diagnostics/GitDoctorModal";
import { MultiRepoExposeModal } from "./features/expose/MultiRepoExposeModal";
import { CommandPalette, type PaletteAction } from "./features/palette/CommandPalette";
import { ProjectTabBar } from "./features/projects/ProjectTabBar";
import { ProjectsSidebar } from "./features/projects/ProjectsSidebar";
import { PrTabView } from "./features/prs/PrTabView";
import { RebaseStudio } from "./features/rebase/RebaseStudio";
import { LiveWorkspace } from "./features/live/LiveWorkspace";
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
  getBranchNetSummary,
  getBranchStacks,
  getCommitDetail,
  getCommitFileDiff,
  getImageDiff,
  getPrDetail,
  getPrFileDiff,
  getRangeFileDiff,
  getWorkingFileDiff,
  initRepo,
  isTauriRuntime,
  listWorktrees,
  loadAppSettings,
  mergeBranch,
  openExternalApp,
  openPrWorktree,
  openRepoObservatory,
  pullCurrent,
  pushCurrent,
  resolveConflictFile,
  resolveConflictSide,
  restoreSnapshot,
  revertCommit,
  runGitDoctor,
  scanWorkspaceFolders,
  saveAppSettings,
  setWindowAppearance,
  stageAllSafe,
  stageFiles,
  stageHunk,
  stageLines,
  unstageAll,
  unstageFiles,
  upsertStagingLane,
} from "./bridge/gcosmosBridge";
import type { FileDiff, MutationResult, ProjectTabRef, WorkingTreeFile, WorktreeInfo, ZoomOrbit } from "./bridge/types";
import { DEFAULT_APP_SETTINGS, useAppStore } from "./stores/appStore";

type ActiveView = ReturnType<typeof useAppStore.getState>["activeView"];

const VIEWS: { id: ActiveView; label: string; title: string; icon: typeof Radio }[] = [
  { id: "live", label: "Live", title: "Live: what is changing right now in your checkouts", icon: Radio },
  { id: "history", label: "History", title: "History: commit graph, branches, stashes and tags", icon: GitBranch },
  { id: "constellation", label: "Constellation", title: "Constellation: map of branches, worktrees and pull requests", icon: Activity },
  { id: "staging", label: "Staging", title: "Staging: choose files, hunks or lines and commit them", icon: GitCommitHorizontal },
  { id: "conflicts", label: "Conflicts", title: "Conflicts: resolve merge and rebase conflicts", icon: AlertTriangle },
  { id: "rebase", label: "Rebase", title: "Rebase: reorder, reword, combine or drop commits", icon: Wand2 },
  { id: "orbit", label: "Orbit", title: "Orbit: worktrees, stacked branches, submodules and Git LFS", icon: Layers },
  { id: "explore", label: "Explore", title: "Explore: bisect, file history, blame and search", icon: Compass },
];

const OPERATION_NAMES: Record<string, string> = {
  merge: "Merge",
  rebase: "Rebase",
  cherryPick: "Cherry-pick",
  revert: "Revert",
};

const TAGS_SHOWN = 14;

const IMAGE_EXTS = new Set(["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "ico"]);

function isImagePath(path: string): boolean {
  const ext = path.split(".").pop()?.toLowerCase() ?? "";
  return IMAGE_EXTS.has(ext);
}

export function App() {
  const {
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
    worktreesByProject,
    stackBranchesByProject,
    prsByProject,
    activeTabByProject,
    activeView,
    graphScope,
    inspectorVisible,
    zoomOrbit,
    expandedCapsuleIds,
    searchQuery,
    diffViewMode,
    zenDiff,
    selectedCommitOid,
    commitDetail,
    commitFileDiff,
    branchNetSummary,
    branchFileDiff,
    liveSummaryMode,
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
    updateStatus,
    liveActivityByProject,
    liveActivityByWorktree,
    liveEvents,
    setRepoInput,
    setReposByFolderId,
    addWorkspaceFolder,
    hydrateAppVersion,
    setUpdateStatus,
    markProjectLive,
    markWorktreeLive,
    markFileLive,
    pushLiveEvent,
    setRecentActivityTarget,
    checkForUpdates,
    installAvailableUpdate,
    setActiveView,
    setGraphScope,
    toggleInspectorVisible,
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
    setProjectStacks,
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
    setBranchNetSummary,
    setBranchFileDiff,
    setLiveSummaryMode,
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
  const [, setLiveClockTick] = useState(0);
  const wtDirtyPathsCacheRef = useRef<Record<string, string[]>>({});

  const [baseRef, setBaseRef] = useState("HEAD");
  const [headRef, setHeadRef] = useState("HEAD");
  const [branchFilter, setBranchFilter] = useState("");
  const [worktreesExpanded, setWorktreesExpanded] = useState(true);
  const [newBranchOpen, setNewBranchOpen] = useState(false);
  const [newBranchName, setNewBranchName] = useState("");
  const [newTagOpen, setNewTagOpen] = useState(false);
  const [newTagName, setNewTagName] = useState("");
  const [newStashOpen, setNewStashOpen] = useState(false);
  const [newStashMsg, setNewStashMsg] = useState("");
  const [fullFileModal, setFullFileModal] = useState<{
    oid: string;
    filePath: string;
    diff: FileDiff | null;
    loading: boolean;
    error: string | null;
  } | null>(null);
  const [commitFileCtxMenu, setCommitFileCtxMenu] = useState<{
    oid: string;
    filePath: string;
    top: number;
    left: number;
  } | null>(null);

  const commitFileCtxRef = useRef<HTMLDivElement | null>(null);
  const repoLoadSeqRef = useRef(0);
  const workingDiffSeqRef = useRef(0);
  const branchDiffSeqRef = useRef(0);
  const prLoadSeqRef = useRef(0);
  /** Key of the checkout the user asked for last, even while it is still loading. */
  const requestedRepoRef = useRef("");
  const [syncing, setSyncing] = useState<"fetch" | "pull" | "push" | null>(null);
  const [allTagsShown, setAllTagsShown] = useState(false);
  const commitFileSeqRef = useRef(0);

  const inspectCommitFileSafe = useCallback(
    (repoPath: string, oid: string, filePath: string) => {
      const seq = ++commitFileSeqRef.current;
      void getCommitFileDiff(repoPath, oid, filePath)
        .then((res) => {
          const st = useAppStore.getState();
          if (
            commitFileSeqRef.current !== seq ||
            st.selectedCommitOid !== oid ||
            normalizeProjectKey(st.summary?.rootPath ?? "") !== normalizeProjectKey(repoPath)
          ) {
            return;
          }
          setCommitFileDiff(res.diff, res.commandEvent);
        })
        .catch((err) => {
          if (commitFileSeqRef.current === seq) {
            setError(String(err));
          }
        });
    },
    [setCommitFileDiff, setError]
  );

  const openFullFileModal = useCallback(
    (oid: string, filePath: string) => {
      if (!summary) return;
      setCommitFileCtxMenu(null);
      setFullFileModal({ oid, filePath, diff: null, loading: true, error: null });
      void getCommitFileDiff(summary.rootPath, oid, filePath, true)
        .then((res) => {
          appendCommandEvent(res.commandEvent);
          setFullFileModal((cur) =>
            cur && cur.oid === oid && cur.filePath === filePath
              ? { ...cur, diff: res.diff, loading: false }
              : cur
          );
        })
        .catch((err) => {
          setFullFileModal((cur) =>
            cur && cur.oid === oid && cur.filePath === filePath
              ? { ...cur, loading: false, error: String(err) }
              : cur
          );
        });
    },
    [appendCommandEvent, summary]
  );

  useEffect(() => {
    if (!commitFileCtxMenu) return;
    const onMouseDown = (e: MouseEvent) => {
      if (commitFileCtxRef.current && !commitFileCtxRef.current.contains(e.target as Node)) {
        setCommitFileCtxMenu(null);
      }
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") setCommitFileCtxMenu(null);
    };
    window.addEventListener("mousedown", onMouseDown);
    window.addEventListener("keydown", onKeyDown);
    return () => {
      window.removeEventListener("mousedown", onMouseDown);
      window.removeEventListener("keydown", onKeyDown);
    };
  }, [commitFileCtxMenu]);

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
      const seq = ++workingDiffSeqRef.current;
      if (!file) {
        setActiveWorkingDiff(null);
        setActiveImageDiff(null);
        return;
      }
      try {
        if (isImagePath(file.path)) {
          const img = await getImageDiff(repoPath, file.path, file.staged);
          if (seq !== workingDiffSeqRef.current) return;
          setActiveImageDiff(img);
          setActiveWorkingDiff(null);
        } else {
          const res = await getWorkingFileDiff(
            repoPath,
            file.path,
            file.staged,
            file.status === "untracked"
          );
          if (seq !== workingDiffSeqRef.current) return;
          setActiveImageDiff(null);
          setActiveWorkingDiff(res.diff, res.commandEvent);
        }
      } catch (err) {
        if (seq !== workingDiffSeqRef.current) return;
        // Never leave another file's diff under this file's name.
        setActiveWorkingDiff(null);
        setActiveImageDiff(null);
        setError(String(err));
      }
    },
    [setActiveImageDiff, setActiveWorkingDiff, setError]
  );

  const loadRepo = useCallback(
    async (
      targetPath: string,
      commitLimitOverride?: number,
      silent = false,
      focusFilePath?: string | null,
      preserveSelection = false
    ) => {
      if (!silent) {
        setLoading(true);
        setError(null);
      }
      const loadSeq = ++repoLoadSeqRef.current;
      requestedRepoRef.current = normalizeProjectKey(targetPath);
      setActivityPulse((p) => p + 1);
      try {
        const st = useAppStore.getState();
        const isDifferentRoot =
          normalizeProjectKey(st.summary?.rootPath ?? "") !== normalizeProjectKey(targetPath);
        if (isDifferentRoot) {
          setLiveSummaryMode("overall");
        }
        const limit = commitLimitOverride ?? st.settings.commitLimit ?? 300;
        const previousPaths = new Set(st.workingTree.map((f) => f.path));
        const payload = await openRepoObservatory(targetPath, limit, st.graphScope);
        if (repoLoadSeqRef.current !== loadSeq) {
          return;
        }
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
        requestedRepoRef.current = normalizeProjectKey(payload.summary.rootPath);
        if (!silent) setRepoInput(payload.summary.rootPath);
        const headBranch = payload.summary.headRef ?? "HEAD";
        const secondBranch =
          payload.summary.localBranches.find((b) => b.name !== headBranch)?.name ??
          headBranch;
        // A background refresh must not overwrite refs the user typed into the merge preview.
        if (isDifferentRoot || st.summary?.headRef !== payload.summary.headRef) {
          setBaseRef(headBranch);
          setHeadRef(secondBranch);
        }

        const focusedFile = focusFilePath
          ? payload.workingTree.find((f) => f.path === focusFilePath)
          : undefined;
        const newlyAddedOrModified =
          silent && !preserveSelection
            ? payload.workingTree.find((f) => !previousPaths.has(f.path))
            : undefined;
        const currentSelected = useAppStore.getState().selectedWorkingFile;
        const currentPreserved =
          currentSelected &&
          payload.workingTree.find(
            (f) => f.path === currentSelected.path && f.staged === currentSelected.staged
          )
            ? currentSelected
            : undefined;
        const matchingFile = preserveSelection
          ? currentPreserved ?? payload.workingTree[0] ?? null
          : focusedFile ?? newlyAddedOrModified ?? currentPreserved ?? payload.workingTree[0] ?? null;
        selectWorkingFile(matchingFile);
        void loadWorkingDiff(payload.summary.rootPath, matchingFile);

        const prevBranchPath = useAppStore.getState().branchFileDiff?.path ?? null;
        void getBranchNetSummary(payload.summary.rootPath)
          .then((net) => {
            if (repoLoadSeqRef.current !== loadSeq) return;
            const diffSeq = ++branchDiffSeqRef.current;
            setBranchNetSummary(net);
            if (!net || net.files.length === 0) {
              setBranchFileDiff(null);
              return;
            }
            const firstTarget =
              (prevBranchPath
                ? net.files.find((f) => f.path === prevBranchPath)
                : undefined) ?? net.files[0];
            void getRangeFileDiff(
              payload.summary.rootPath,
              net.baseOid,
              net.headOid,
              firstTarget.path
            )
              .then((res) => {
                if (branchDiffSeqRef.current === diffSeq) setBranchFileDiff(res.diff, res.commandEvent);
              })
              .catch(() => {});
          })
          .catch(() => {
            if (repoLoadSeqRef.current !== loadSeq) return;
            setBranchNetSummary(null);
            setBranchFileDiff(null);
          });
      } catch (err) {
        if (repoLoadSeqRef.current === loadSeq) setError(String(err));
      } finally {
        if (!silent) setLoading(false);
      }
    },
    [loadWorkingDiff, selectWorkingFile, setError, setLoading, setObservatoryData, setRepoInput]
  );

  const refreshProjectWorktrees = useCallback(
    async (projectRoot: string, autoFocusIfDefault = false) => {
      try {
        const wts = await listWorktrees(projectRoot);
        setProjectWorktrees(projectRoot, wts);

        const state = useAppStore.getState();
        const key = normalizeProjectKey(projectRoot);
        const nowMs = Date.now();
        const cutoffSec = Math.floor(nowMs / 1000) - 48 * 3600;
        if (
          autoFocusIfDefault &&
          state.activeView === "live" &&
          state.liveFollowEnabled &&
          !state.activeTabByProject[key] &&
          normalizeProjectKey(state.activeProjectRoot ?? "") === key
        ) {
          const scoreWt = (wt: WorktreeInfo) => {
            const obs = state.liveActivityByWorktree[normalizeProjectKey(wt.path)] ?? 0;
            const disk = (wt.lastActivityEpoch ?? 0) * 1000;
            const act = Math.max(obs, disk);
            const live = act > 0 && nowMs - act <= 180_000 ? 1 : 0;
            return { live, act, dirty: wt.dirtyCount ?? 0, isMain: wt.isMain ? 1 : 0 };
          };
          const sorted = [...wts].sort((a, b) => {
            const sa = scoreWt(a);
            const sb = scoreWt(b);
            if (sa.live !== sb.live) return sb.live - sa.live;
            if (sa.act !== sb.act) return sb.act - sa.act;
            if (sa.dirty !== sb.dirty) return sb.dirty - sa.dirty;
            return sb.isMain - sa.isMain;
          });
          const hottest = sorted[0];
          if (
            hottest &&
            !hottest.isMain &&
            ((hottest.lastActivityEpoch ?? 0) >= cutoffSec || scoreWt(hottest).live === 1)
          ) {
            setActiveProjectTab(projectRoot, { kind: "worktree", path: hottest.path });
            void loadRepo(hottest.path, undefined, true);
          }
        }
      } catch {
        // non-fatal if git worktree list unavailable
      }
    },
    [loadRepo, setActiveProjectTab, setProjectWorktrees]
  );

  const refreshProjectStacks = useCallback(
    async (projectRoot: string) => {
      try {
        const stacks = await getBranchStacks(projectRoot);
        setProjectStacks(projectRoot, stacks);
      } catch {
        // non-fatal
      }
    },
    [setProjectStacks]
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
      const seq = ++prLoadSeqRef.current;
      setPrDetailLoading(true);
      setActivePrDetail(null);
      setActivePrFileDiff(null);
      try {
        const detail = await getPrDetail(projectRoot, prNumber);
        if (seq !== prLoadSeqRef.current) return;
        setActivePrDetail(detail);
        if (detail.files.length > 0) {
          const diffRes = await getPrFileDiff(projectRoot, prNumber, detail.files[0].path);
          // The user may have picked another file in the meantime.
          if (seq === prLoadSeqRef.current && !useAppStore.getState().activePrFileDiff) {
            setActivePrFileDiff(diffRes.diff, diffRes.commandEvent);
          }
        }
      } catch (err) {
        if (seq === prLoadSeqRef.current) setError(String(err));
      } finally {
        if (seq === prLoadSeqRef.current) setPrDetailLoading(false);
      }
    },
    [setActivePrDetail, setActivePrFileDiff, setError, setPrDetailLoading]
  );

  const selectProjectTab = useCallback(
    (projectRoot: string, tab: ProjectTabRef, focusFilePath?: string | null) => {
      setActiveProjectRoot(projectRoot);
      setActiveProjectTab(projectRoot, tab);
      if (tab.kind === "main") {
        void loadRepo(projectRoot, undefined, false, focusFilePath);
      } else if (tab.kind === "worktree") {
        void loadRepo(tab.path, undefined, false, focusFilePath);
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
      const hasSavedTab = Boolean(state.activeTabByProject[key]);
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
        void refreshProjectWorktrees(projectRoot, !hasSavedTab);
        void refreshProjectStacks(projectRoot);
        void refreshProjectPrs(projectRoot);
      }
    },
    [
      loadPrWorkspace,
      loadRepo,
      refreshProjectPrs,
      refreshProjectStacks,
      refreshProjectWorktrees,
      setActiveProjectRoot,
    ]
  );

  const rescanWorkspace = useCallback(
    async (customPath?: string, commitLimitOverride?: number) => {
      if (customPath) {
        addWorkspaceFolder(customPath);
      }
      const folders = useAppStore.getState().settings.workspaceFolders;
      try {
        const byFolder = await scanWorkspaceFolders(folders);
        setReposByFolderId(byFolder);
        const repos = useAppStore.getState().workspaceRepos;
        const currentInput = useAppStore.getState().repoInput;
        const currentRoot = useAppStore.getState().activeProjectRoot;
        const lastSavedRoot = useAppStore.getState().settings.lastProjectRoot;
        const cutoffSec = Math.floor(Date.now() / 1000) - 48 * 3600;
        const isLiveRepo = (r: typeof repos[number]) =>
          (r.lastActivityEpoch ?? 0) >= cutoffSec;
        const preferred =
          (currentRoot &&
            repos.find((r) => normalizeProjectKey(r.rootPath) === normalizeProjectKey(currentRoot))) ??
          (lastSavedRoot &&
            repos.find((r) => normalizeProjectKey(r.rootPath) === normalizeProjectKey(lastSavedRoot))) ??
          repos.find((r) => normalizeProjectKey(r.rootPath) === normalizeProjectKey(currentInput)) ??
          repos.find(isLiveRepo) ??
          repos[0];
        if (preferred) {
          setActiveProjectRoot(preferred.rootPath);
          void loadRepo(preferred.rootPath, commitLimitOverride);
          if (useAppStore.getState().settings.autoLoadPrsAndWorktrees) {
            const isDefaultTab = !useAppStore.getState().activeTabByProject[normalizeProjectKey(preferred.rootPath)];
            void refreshProjectWorktrees(preferred.rootPath, isDefaultTab);
            void refreshProjectStacks(preferred.rootPath);
            void refreshProjectPrs(preferred.rootPath);
            for (const r of repos.filter(isLiveRepo).slice(0, 12)) {
              if (normalizeProjectKey(r.rootPath) !== normalizeProjectKey(preferred.rootPath)) {
                void refreshProjectWorktrees(r.rootPath, false);
              }
            }
          }
        } else if (currentInput) {
          setActiveProjectRoot(currentInput);
          void loadRepo(currentInput, commitLimitOverride);
        }
      } catch (err) {
        showToast("error", `Could not scan your folders: ${String(err)}`);
        const fallback = useAppStore.getState().activeProjectRoot ?? useAppStore.getState().repoInput;
        if (fallback) {
          setActiveProjectRoot(fallback);
          void loadRepo(fallback, commitLimitOverride);
        }
      }
    },
    [
      addWorkspaceFolder,
      loadRepo,
      refreshProjectPrs,
      refreshProjectWorktrees,
      refreshProjectStacks,
      setActiveProjectRoot,
      setReposByFolderId,
      showToast,
    ]
  );

  const runMutation = useCallback(
    async (
      fn: () => Promise<MutationResult>,
      refreshWorkspace = false
    ): Promise<boolean> => {
      if (!summary) return false;
      const repoKey = normalizeProjectKey(summary.rootPath);
      // Reloading must not pull the user back after they moved on to another project.
      const reload = async (silent: boolean) => {
        if (requestedRepoRef.current === repoKey) {
          await loadRepo(summary.rootPath, undefined, silent, null, silent);
        }
      };
      setLoading(true);
      setError(null);
      try {
        const res = await fn();
        appendCommandEvent(res.commandEvent);
        showToast("success", res.summary);
        await reload(false);
        if (refreshWorkspace) {
          const folders = useAppStore.getState().settings.workspaceFolders;
          scanWorkspaceFolders(folders).then(setReposByFolderId).catch(() => {});
        }
        return true;
      } catch (err) {
        // A failed merge or rebase still changes the repository, so refresh, then show the reason.
        await reload(true);
        setError(String(err));
        return false;
      } finally {
        setLoading(false);
      }
    },
    [appendCommandEvent, loadRepo, setError, setLoading, setReposByFolderId, showToast, summary]
  );

  const runSync = useCallback(
    async (kind: "fetch" | "pull" | "push") => {
      if (!summary) return;
      const root = summary.rootPath;
      setSyncing(kind);
      try {
        await runMutation(() =>
          kind === "fetch"
            ? fetchRemote(root, null)
            : kind === "pull"
              ? pullCurrent(root, useAppStore.getState().settings.defaultPullRebase)
              : pushCurrent(root, false)
        );
      } finally {
        setSyncing(null);
      }
    },
    [runMutation, summary]
  );

  const saveCheckpoint = useCallback(
    async (label: string): Promise<boolean> => {
      if (!summary) return false;
      try {
        const snap = await captureSnapshot(summary.rootPath, label);
        setSnapshots([snap, ...useAppStore.getState().snapshots]);
        showToast("success", `Saved snapshot: ${snap.actionLabel}`);
        return true;
      } catch (err) {
        setError(String(err));
        return false;
      }
    },
    [setError, setSnapshots, showToast, summary]
  );

  const mergeWithConfirm = useCallback(
    async (source: string, target: string, checkoutFirst: boolean) => {
      if (!summary) return;
      const ok = await confirmAction({
        title: `Merge ${source} into ${target}?`,
        message: `${
          checkoutFirst ? `gCosmos switches to ${target} first. ` : ""
        }If both sides changed the same lines, the merge stops and you can resolve or abort it in Conflicts.`,
        confirmLabel: "Merge",
      });
      if (!ok) return;
      await runMutation(async () => {
        if (checkoutFirst) await checkoutBranch(summary.rootPath, target);
        return mergeBranch(summary.rootPath, source);
      });
    },
    [runMutation, summary]
  );

  const dropStashWithConfirm = useCallback(
    async (reference: string) => {
      if (!summary) return;
      const message = useAppStore.getState().stashes.find((s) => s.reference === reference)?.message;
      const ok = await confirmAction({
        title: `Delete ${reference}?`,
        message: `${message ? `"${message}" ` : "The stashed changes "}will be deleted. They are not part of any branch, so this can't be undone here.`,
        confirmLabel: "Delete stash",
        danger: true,
      });
      if (ok) await runMutation(() => dropStash(summary.rootPath, reference));
    },
    [runMutation, summary]
  );

  /** Opens one of the eight views, leaving a pull request tab if one is open. */
  const goToView = useCallback(
    (view: ActiveView) => {
      const st = useAppStore.getState();
      const root = st.activeProjectRoot;
      if (root) {
        if (st.activeTabByProject[normalizeProjectKey(root)]?.kind === "pr") {
          selectProjectTab(root, { kind: "main" });
        }
        if (view === "constellation") void refreshProjectStacks(root);
      }
      setActiveView(view);
    },
    [refreshProjectStacks, selectProjectTab, setActiveView]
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
    void hydrateAppVersion();
    void loadAppSettings(DEFAULT_APP_SETTINGS)
      .then((loaded) => {
        hydrateSettings(loaded);
        void setWindowAppearance(1.0, loaded.backdropEffect).catch(() => {});
        void rescanWorkspace(undefined, loaded.commitLimit);
      })
      .catch(() => {
        void rescanWorkspace();
      });

    const initialTimer = window.setTimeout(() => {
      void checkForUpdates(false);
    }, 2000);
    const intervalTimer = window.setInterval(() => {
      void checkForUpdates(false);
    }, 600_000);

    let unlisten: (() => void) | undefined;
    if (isTauriRuntime()) {
      void listen<{ stage: string; version: string; message?: string }>(
        "updater-progress",
        (ev) => {
          const cur = useAppStore.getState().updateStatus;
          const rel =
            cur.state === "available" ||
            cur.state === "downloading" ||
            cur.state === "installing" ||
            cur.state === "failed"
              ? cur.release
              : null;
          if (!rel) return;
          if (ev.payload.stage === "installing") {
            setUpdateStatus({ state: "installing", release: rel });
          } else if (ev.payload.stage === "downloading") {
            setUpdateStatus({ state: "downloading", release: rel });
          }
        }
      ).then((fn) => {
        unlisten = fn;
      });
    }

    const onBeforeUnload = () => {
      void saveAppSettings(useAppStore.getState().settings).catch(() => {});
    };
    window.addEventListener("beforeunload", onBeforeUnload);

    return () => {
      window.removeEventListener("beforeunload", onBeforeUnload);
      window.clearTimeout(initialTimer);
      window.clearInterval(intervalTimer);
      unlisten?.();
    };
  }, []);

  useEffect(() => {
    if (!activeProjectRoot || !isTauriRuntime()) return;
    let inFlight = false;
    let lastPrRefresh = 0;
    let lastWorkspaceSweep = 0;

    const timer = window.setInterval(async () => {
      const state = useAppStore.getState();
      if (inFlight || state.loading || document.hidden) return;
      inFlight = true;
      try {
        const nowMs = Date.now();
        setLiveClockTick((t) => (t + 1) % 10_000);
        if (
          state.recentActivityTarget?.observedAt &&
          nowMs - state.recentActivityTarget.observedAt > 180_000
        ) {
          setRecentActivityTarget(null);
        }
        if (nowMs - lastWorkspaceSweep >= 12_000) {
          lastWorkspaceSweep = nowMs;
          try {
            const byFolder = await scanWorkspaceFolders(state.settings.workspaceFolders);
            setReposByFolderId(byFolder);
          } catch {
            // non-fatal sweep error
          }
        }

        const latestState = useAppStore.getState();
        const cutoffSec = Math.floor(nowMs / 1000) - 48 * 3600;
        const monitorRoots: string[] = [];
        const seenRoots = new Set<string>();
        const addRoot = (p: string) => {
          const k = normalizeProjectKey(p);
          if (!seenRoots.has(k)) {
            seenRoots.add(k);
            monitorRoots.push(p);
          }
        };
        if (latestState.activeProjectRoot) {
          addRoot(latestState.activeProjectRoot);
        }
        for (const r of latestState.workspaceRepos) {
          if (monitorRoots.length >= 10) break;
          const rk = normalizeProjectKey(r.rootPath);
          const projLive = (latestState.liveActivityByProject[rk] ?? 0) > 0 && nowMs - (latestState.liveActivityByProject[rk] ?? 0) <= 180_000;
          if ((r.lastActivityEpoch ?? 0) >= cutoffSec || projLive) {
            addRoot(r.rootPath);
          }
        }

        if (monitorRoots.length === 0) return;

        const probed = await Promise.all(
          monitorRoots.map(async (projRoot) => {
            try {
              const wts = await listWorktrees(projRoot);
              return { projRoot, wts };
            } catch {
              return null;
            }
          })
        );

        let crossTarget: {
          projectRoot: string;
          projectName: string;
          wt: WorktreeInfo;
          isNewWt: boolean;
          focusFile: string | null;
        } | null = null;
        let activeHeadOrBranchChanged = false;
        const activeProjKey = latestState.activeProjectRoot
          ? normalizeProjectKey(latestState.activeProjectRoot)
          : null;

        for (const entry of probed) {
          if (!entry) continue;
          const { projRoot, wts: latest } = entry;
          const projKey = normalizeProjectKey(projRoot);
          const projName = projRoot.replace(/\\/g, "/").split("/").filter(Boolean).pop() ?? projRoot;
          const prevList = latestState.worktreesByProject[projKey] ?? [];
          if (prevList.length === 0) {
            setProjectWorktrees(projRoot, latest);
            continue;
          }

          const prevMap = new Map(prevList.map((w) => [normalizeProjectKey(w.path), w]));
          const newlyCreated: WorktreeInfo[] = [];
          const changed: WorktreeInfo[] = [];
          const focusFileByWtKey: Record<string, string | null> = {};

          for (const wt of latest) {
            const wtKey = normalizeProjectKey(wt.path);
            const wtLabel =
              wt.branch ??
              wt.path.replace(/\\/g, "/").split("/").filter(Boolean).pop() ??
              wt.path;
            const prev = prevMap.get(wtKey);
            if (!prev) {
              markWorktreeLive(wt.path, nowMs);
              markProjectLive(projRoot, nowMs);
              newlyCreated.push(wt);
              if (projKey === activeProjKey) activeHeadOrBranchChanged = true;
              pushLiveEvent(
                "worktreeCreated",
                wtLabel,
                wt.path,
                wt.isMain,
                `Created worktree "${wtLabel}"`,
                projRoot,
                projName
              );
            } else {
              const didBranch = prev.branch !== wt.branch;
              const didHead = prev.headOid !== wt.headOid;
              const didDirty = (prev.dirtyCount ?? 0) !== (wt.dirtyCount ?? 0);
              const didMtime =
                (wt.lastActivityEpoch ?? 0) > (prev.lastActivityEpoch ?? 0) &&
                (prev.lastActivityEpoch ?? 0) > 0;
              if (didBranch || didHead || didDirty || didMtime) {
                markWorktreeLive(wt.path, nowMs);
                markProjectLive(projRoot, nowMs);
                changed.push(wt);

                let changedFileHint: string | null = null;
                if ((wt.dirtyCount ?? 0) > 0 && (didDirty || didMtime)) {
                  try {
                    const miniObs = await openRepoObservatory(wt.path, 1, "current");
                    const prevPaths = new Set(wtDirtyPathsCacheRef.current[wtKey] ?? []);
                    const nextPaths = miniObs.workingTree.map((f) => f.path);
                    const freshFiles = nextPaths.filter((p) => !prevPaths.has(p));
                    const markPaths = freshFiles.length > 0 ? freshFiles : nextPaths.slice(0, 10);
                    for (const fp of markPaths) {
                      markFileLive(wt.path, fp, nowMs);
                    }
                    changedFileHint = freshFiles[0] ?? nextPaths[0] ?? null;
                    focusFileByWtKey[wtKey] = changedFileHint;
                    wtDirtyPathsCacheRef.current[wtKey] = nextPaths;
                  } catch {
                    // ignore file inspection failure
                  }
                }

                if (didBranch) {
                  if (projKey === activeProjKey) activeHeadOrBranchChanged = true;
                  pushLiveEvent(
                    "branchSwitched",
                    wtLabel,
                    wt.path,
                    wt.isMain,
                    `Switched branch to ${wt.branch ?? "detached"}`,
                    projRoot,
                    projName
                  );
                } else if (didHead) {
                  if (projKey === activeProjKey) activeHeadOrBranchChanged = true;
                  pushLiveEvent(
                    "commitLanded",
                    wtLabel,
                    wt.path,
                    wt.isMain,
                    `New commit ${wt.headOid.slice(0, 7)} on ${wtLabel}`,
                    projRoot,
                    projName
                  );
                } else {
                  const curDirty = wt.dirtyCount ?? 0;
                  const prevDirty = prev.dirtyCount ?? 0;
                  const delta = curDirty - prevDirty;
                  const fileLeaf = changedFileHint
                    ? changedFileHint.replace(/\\/g, "/").split("/").pop()
                    : null;
                  const desc =
                    curDirty === 0
                      ? "Working tree cleaned"
                      : fileLeaf
                        ? `${fileLeaf} (${curDirty} changed)`
                        : delta > 0
                          ? `+${delta} modified (${curDirty} total)`
                          : `${curDirty} uncommitted file(s)`;
                  pushLiveEvent("filesChanged", wtLabel, wt.path, wt.isMain, desc, projRoot, projName);
                }
              }
            }
          }

          setProjectWorktrees(projRoot, latest);

          const primary =
            newlyCreated[0] ??
            changed.sort((a, b) => (b.lastActivityEpoch ?? 0) - (a.lastActivityEpoch ?? 0))[0];
          if (primary) {
            const isNewWt = newlyCreated.length > 0;
            const pKey = normalizeProjectKey(primary.path);
            if (
              !crossTarget ||
              (isNewWt && !crossTarget.isNewWt) ||
              (!isNewWt && (primary.lastActivityEpoch ?? 0) > (crossTarget.wt.lastActivityEpoch ?? 0))
            ) {
              crossTarget = {
                projectRoot: projRoot,
                projectName: projName,
                wt: primary,
                isNewWt,
                focusFile: focusFileByWtKey[pKey] ?? null,
              };
            }
          }
        }

        const curRoot = latestState.activeProjectRoot;
        const curKey = curRoot ? normalizeProjectKey(curRoot) : null;
        const curTab = curKey
          ? latestState.activeTabByProject[curKey] ?? { kind: "main" as const }
          : null;
        const activeCheckoutKey =
          curRoot && curTab
            ? curTab.kind === "main"
              ? normalizeProjectKey(curRoot)
              : curTab.kind === "worktree"
                ? normalizeProjectKey(curTab.path)
                : null
            : null;

        if (crossTarget) {
          const tProjKey = normalizeProjectKey(crossTarget.projectRoot);
          const tWtKey = normalizeProjectKey(crossTarget.wt.path);
          const label =
            crossTarget.wt.branch ??
            crossTarget.wt.path.replace(/\\/g, "/").split("/").filter(Boolean).pop() ??
            crossTarget.wt.path;
          const pillLabel = tProjKey === curKey ? label : `${crossTarget.projectName} · ${label}`;

          if (crossTarget.isNewWt) {
            showToast("info", `Live: New worktree "${pillLabel}" detected`);
          }
          if (
            useAppStore.getState().activeView === "live" &&
            useAppStore.getState().liveFollowEnabled
          ) {
            setRecentActivityTarget(null);
            if (activeCheckoutKey === tWtKey && curKey === tProjKey) {
              void loadRepo(crossTarget.wt.path, undefined, true, crossTarget.focusFile);
            } else {
              selectProjectTab(
                crossTarget.projectRoot,
                crossTarget.wt.isMain
                  ? { kind: "main" }
                  : { kind: "worktree", path: crossTarget.wt.path },
                crossTarget.focusFile
              );
            }
          } else {
            setRecentActivityTarget({
              projectRoot: crossTarget.projectRoot,
              projectName: crossTarget.projectName,
              worktreePath: crossTarget.wt.path,
              label: pillLabel,
              isMain: crossTarget.wt.isMain,
              observedAt: nowMs,
            });
            if (activeCheckoutKey === tWtKey && curKey === tProjKey) {
              void loadRepo(crossTarget.wt.path, undefined, true, null, true);
            }
          }
        }

        if (
          activeHeadOrBranchChanged &&
          curRoot &&
          latestState.settings.autoLoadPrsAndWorktrees &&
          nowMs - lastPrRefresh >= 35_000
        ) {
          lastPrRefresh = nowMs;
          void refreshProjectPrs(curRoot);
        }
      } catch {
        // non-fatal poll failure
      } finally {
        inFlight = false;
      }
    }, 3500);

    return () => window.clearInterval(timer);
  }, [
    activeProjectRoot,
    loadRepo,
    markFileLive,
    markProjectLive,
    markWorktreeLive,
    pushLiveEvent,
    refreshProjectPrs,
    selectProjectTab,
    setProjectWorktrees,
    setRecentActivityTarget,
    setReposByFolderId,
    showToast,
  ]);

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
    const repoPath = summary.rootPath;
    const targetOid = selectedCommitOid;
    const fileSeq = ++commitFileSeqRef.current;
    const stBefore = useAppStore.getState();
    const prevPath =
      stBefore.commitDetail?.commit.oid === targetOid
        ? stBefore.commitFileDiff?.path ?? null
        : null;
    getCommitDetail(repoPath, targetOid)
      .then((res) => {
        const st = useAppStore.getState();
        if (
          cancelled ||
          st.selectedCommitOid !== targetOid ||
          normalizeProjectKey(st.summary?.rootPath ?? "") !== normalizeProjectKey(repoPath)
        ) {
          return;
        }
        setCommitDetail(res.detail, res.commandEvent);
        const firstTarget =
          (prevPath && res.detail.files.find((f) => f.path === prevPath)) ??
          res.detail.files[0];
        if (firstTarget) {
          void getCommitFileDiff(repoPath, res.detail.commit.oid, firstTarget.path)
            .then((diffRes) => {
              const latest = useAppStore.getState();
              if (
                !cancelled &&
                commitFileSeqRef.current === fileSeq &&
                latest.selectedCommitOid === targetOid &&
                normalizeProjectKey(latest.summary?.rootPath ?? "") === normalizeProjectKey(repoPath)
              ) {
                setCommitFileDiff(diffRes.diff, diffRes.commandEvent);
              }
            })
            .catch(() => {});
        } else {
          setCommitFileDiff(null);
        }
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [summary?.rootPath, selectedCommitOid]);

  useEffect(() => {
    if (!toast) return;
    const visibleMs = toast.kind === "error" ? 9000 : 3500;
    const t = setTimeout(() => useAppStore.setState({ toast: null }), visibleMs);
    return () => clearTimeout(t);
  }, [toast]);

  // Global shortcuts: Ctrl+, Settings, Ctrl+B Sidebar, Ctrl+K Palette, Ctrl+Shift+Z Zen Diff, Ctrl+Shift+T Time Machine, Ctrl+Shift+O Exposé, 1..8 views
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (useConfirmStore.getState().request) return;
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
      const target = e.target as HTMLElement | null;
      const typing =
        target?.tagName === "INPUT" ||
        target?.tagName === "TEXTAREA" ||
        target?.tagName === "SELECT" ||
        target?.isContentEditable;
      if (!typing && !e.ctrlKey && !e.altKey && !e.shiftKey && !e.metaKey && !isModalOpen()) {
        const view = VIEWS[Number(e.key) - 1];
        if (view) goToView(view.id);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [
    goToView,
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
      const onCurrent = summary.headRef === targetRef || summary.headOid === targetOid;
      if (!onCurrent && !summary.localBranches.some((b) => b.name === targetRef)) {
        // Without a branch there is nothing to merge into, and falling back to the current one would surprise.
        showToast("info", "Drop onto a commit that has a local branch to merge into it.");
        return;
      }
      void mergeWithConfirm(
        src.refLabel,
        onCurrent ? summary.headRef ?? "the current commit" : targetRef,
        !onCurrent
      );
    },
    [clearGhostDrag, mergeWithConfirm, showToast, summary]
  );

  const paletteActions = useMemo<PaletteAction[]>(() => {
    const list: PaletteAction[] = [
      { id: "v-0", label: "View: Live Activity Monitor", category: "View", shortcut: "1", run: () => goToView("live") },
      { id: "v-1", label: "View: Git History (Standard Graph)", category: "View", shortcut: "2", run: () => goToView("history") },
      { id: "v-1b", label: "View: Constellation (Visual Canvas)", category: "View", shortcut: "3", run: () => goToView("constellation") },
      { id: "v-2", label: "View: Staging & Smart Buckets", category: "View", shortcut: "4", run: () => goToView("staging") },
      { id: "v-3", label: "View: Conflict Resolver", category: "View", shortcut: "5", run: () => goToView("conflicts") },
      { id: "v-4", label: "View: Visual Rebase & Smart Absorb", category: "View", shortcut: "6", run: () => goToView("rebase") },
      { id: "v-5", label: "View: Worktree Orbit, Stacks & LFS", category: "View", shortcut: "7", run: () => goToView("orbit") },
      { id: "v-6", label: "View: Bisect Detective & Archaeology", category: "View", shortcut: "8", run: () => goToView("explore") },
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
      {
        id: "check-updates",
        label: "Check for Updates",
        category: "App",
        run: () => {
          void checkForUpdates(true);
        },
      },
    ];

    const installRel =
      updateStatus.state === "available"
        ? updateStatus.release
        : updateStatus.state === "failed"
          ? updateStatus.release
          : null;
    if (installRel) {
      list.push({
        id: "install-update",
        label: `Install Update v${installRel.version} & Restart`,
        category: "App",
        run: () => {
          void installAvailableUpdate();
        },
      });
    }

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
            void saveCheckpoint("Manual checkpoint"),
        },
        { id: "fetch", label: "Fetch All Remotes (Prune)", category: "Sync", run: () => void runSync("fetch") },
        { id: "pull", label: "Pull Current Branch", category: "Sync", run: () => void runSync("pull") },
        { id: "push", label: "Push Current Branch", category: "Sync", run: () => void runSync("push") },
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
    goToView,
    refreshDoctor,
    refreshProjectPrs,
    refreshProjectWorktrees,
    runMutation,
    runSync,
    saveCheckpoint,
    setCloneInitOpen,
    setDoctorOpen,
    setExposeOpen,
    setSettingsOpen,
    setTimeMachineOpen,
    setZoomOrbit,
    settings.ambientEffect,
    settings.theme,
    summary,
    toggleZenDiff,
    updateStatus,
    checkForUpdates,
    installAvailableUpdate,
  ]);

  const createRepository = async (
    create: () => Promise<MutationResult>,
    path: string
  ): Promise<string | null> => {
    try {
      const res = await create();
      appendCommandEvent(res.commandEvent);
      showToast("success", res.summary);
      // When the dialog was closed meanwhile, the user is working elsewhere: don't switch projects.
      if (useAppStore.getState().cloneInitOpen) {
        setCloneInitOpen(false);
        selectProject(path);
      }
      scanWorkspaceFolders(useAppStore.getState().settings.workspaceFolders)
        .then(setReposByFolderId)
        .catch(() => {});
      return null;
    } catch (err) {
      const message = String(err);
      if (!useAppStore.getState().cloneInitOpen) setError(message);
      return message;
    }
  };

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

  const liveCutoffMs = Date.now() - 180_000;
  const anyLiveActivity =
    Object.values(liveActivityByProject).some((t) => t >= liveCutoffMs) ||
    (activeKey ? worktreesByProject[activeKey] ?? [] : []).some(
      (w) =>
        Math.max(
          liveActivityByWorktree[normalizeProjectKey(w.path)] ?? 0,
          (w.lastActivityEpoch ?? 0) * 1000
        ) >= liveCutoffMs
    );
  const visibleTags = allTagsShown ? summary?.tags ?? [] : (summary?.tags ?? []).slice(0, TAGS_SHOWN);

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
        <div className="brand-group" title="Git Cosmos">
          <BrandLogo size={28} />
        </div>

        <nav className="mode-tabs view-tabs" aria-label="Views">
          {VIEWS.map((view, idx) => {
            const Icon = view.icon;
            const active = activeView === view.id && currentProjectTab.kind !== "pr";
            return (
              <button
                key={view.id}
                className={`mode-tab ${active ? "active" : ""}`}
                title={`${view.title} (${idx + 1})`}
                aria-label={view.label}
                aria-current={active ? "page" : undefined}
                onClick={() => goToView(view.id)}
              >
                <Icon size={13} /> <span className="mode-tab-label">{view.label}</span>
                {view.id === "live" && anyLiveActivity && (
                  <span className="pr-check-dot" style={{ background: "var(--accent-emerald)" }} />
                )}
                {view.id === "staging" && workingTree.length > 0 && (
                  <span className="badge badge-coral">{workingTree.length}</span>
                )}
                {view.id === "conflicts" && conflictedFiles.length > 0 && (
                  <span className="badge badge-rose">{conflictedFiles.length}</span>
                )}
              </button>
            );
          })}
        </nav>

        <form
          className="repo-bar"
          style={{ maxWidth: 300 }}
          onSubmit={(e) => {
            e.preventDefault();
            if (repoInput.trim()) selectProject(repoInput.trim());
          }}
        >
          <input
            className="repo-input"
            value={repoInput}
            onChange={(e) => setRepoInput(e.target.value)}
            placeholder="Local repository path..."
            aria-label="Local repository path"
          />
          <button className="btn btn-primary" type="submit" disabled={loading} title="Open Repository">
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

        <div style={{ display: "flex", alignItems: "center", gap: 5, marginLeft: "auto" }}>
          {updateStatus.state === "available" && (
            <button
              className="update-pill available"
              onClick={() => void installAvailableUpdate()}
              title={`Click to auto-update to gCosmos v${updateStatus.release.version} and restart\n${updateStatus.release.releaseNotes || ""}`}
            >
              <ArrowDownCircle size={13} />
              <span>Update v{updateStatus.release.version}</span>
            </button>
          )}
          {updateStatus.state === "downloading" && (
            <div
              className="update-pill busy"
              title={`Downloading gCosmos v${updateStatus.release.version}...`}
            >
              <RefreshCw size={12} className="spin" />
              <span>Updating v{updateStatus.release.version}...</span>
            </div>
          )}
          {updateStatus.state === "installing" && (
            <div
              className="update-pill installing"
              title={`Restarting into gCosmos v${updateStatus.release.version}...`}
            >
              <RefreshCw size={12} className="spin" />
              <span>Restarting v{updateStatus.release.version}...</span>
            </div>
          )}
          {updateStatus.state === "failed" && updateStatus.release && (
            <button
              className="update-pill failed"
              onClick={() => void installAvailableUpdate()}
              title={`Auto-update failed: ${updateStatus.message}\nClick to retry v${updateStatus.release.version}`}
            >
              <AlertTriangle size={12} />
              <span>Retry v{updateStatus.release.version}</span>
            </button>
          )}
          <button className="btn" disabled={!summary || loading} onClick={() => void runSync("fetch")} title="Fetch">
            {syncing === "fetch" ? <RefreshCw size={14} className="spin" /> : <CloudDownload size={14} />}
          </button>
          <button
            className="btn"
            disabled={!summary || loading}
            onClick={() => void runSync("pull")}
            title={settings.defaultPullRebase ? "Pull (--rebase)" : "Pull"}
          >
            {syncing === "pull" ? <RefreshCw size={14} className="spin" /> : <ArrowDownToLine size={14} />}
          </button>
          <button className="btn" disabled={!summary || loading} onClick={() => void runSync("push")} title="Push">
            {syncing === "push" ? <RefreshCw size={14} className="spin" /> : <ArrowUpFromLine size={14} />}
          </button>
          <button className="btn" onClick={() => setExposeOpen(true)} title="Multi-Repo Exposé (Ctrl+Shift+O)">
            <LayoutGrid size={14} color="var(--accent-sky)" />
          </button>
          <button className="btn" onClick={() => setTimeMachineOpen(true)} title="Time Machine (Ctrl+Shift+T)">
            <History size={14} color="var(--accent-violet)" />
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
            <ShieldCheck size={14} color="var(--accent-emerald)" />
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

      <div className={`busy-line ${loading ? "active" : ""}`} aria-hidden="true" />

      {activeOperation !== "none" && activeView !== "conflicts" && (
        <div className="op-banner">
          <span>
            <strong>{OPERATION_NAMES[activeOperation]} in progress.</strong>{" "}
            {conflictedFiles.length > 0
              ? `${conflictedFiles.length} file(s) need a decision.`
              : "All conflicts are resolved. Continue to finish it."}
          </span>
          <button className="btn btn-primary" style={{ padding: "3px 10px", fontSize: 11 }} onClick={() => goToView("conflicts")}>
            Open Conflict Resolver
          </button>
        </div>
      )}

      {error && (
        <div className="error-banner" role="alert">
          <span className="error-text">{error}</span>
          <button className="btn" style={{ padding: "2px 8px", fontSize: 11 }} onClick={() => setError(null)}>
            Dismiss
          </button>
        </div>
      )}

      {toast && (
        <div className={`toast toast-${toast.kind}`} role={toast.kind === "error" ? "alert" : "status"}>
          <span className="error-text">{toast.message}</span>
          <button
            className="btn-icon"
            aria-label="Dismiss message"
            onClick={() => useAppStore.setState({ toast: null })}
          >
            <X size={12} />
          </button>
        </div>
      )}

      <div className="workspace-frame">
        {!zenDiff && (
          <ProjectsSidebar
            onSelectProject={selectProject}
            onSelectTab={selectProjectTab}
            onRescanWorkspace={() => rescanWorkspace()}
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
                  return false;
                }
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
            await assignFileToLane(summary.rootPath, laneId, filePath).then(setLanes).catch((err) => setError(String(err)));
          }}
          onUpsertLane={async (lane) => {
            if (!summary) return;
            await upsertStagingLane(summary.rootPath, lane).then(setLanes).catch((err) => setError(String(err)));
          }}
          onDeleteLane={async (laneId) => {
            if (!summary) return;
            await deleteStagingLane(summary.rootPath, laneId).then(setLanes).catch((err) => setError(String(err)));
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
          onResolveWithSide={(fp, useTheirs) =>
            runMutation(() => resolveConflictSide(summary.rootPath, fp, useTheirs))
          }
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
            setActiveView("history");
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

      {(activeView === "live" || activeView === "history" || activeView === "constellation") && (() => {
        const projectWorktrees = activeKey ? worktreesByProject[activeKey] ?? [] : [];
        const linkedWorktrees = projectWorktrees.filter((w) => !w.isMain);
        const wtOids: Record<string, string> = {};
        for (const wt of linkedWorktrees) {
          if (wt.headOid) {
            wtOids[wt.headOid] =
              wt.branch ??
              wt.path.replace(/\\/g, "/").split("/").filter(Boolean).pop() ??
              wt.path;
          }
        }
        const nowSec = Math.floor(Date.now() / 1000);
        const isWtLiveTop = (wt: (typeof projectWorktrees)[number]) => {
          const observedMs = liveActivityByWorktree[normalizeProjectKey(wt.path)] ?? 0;
          const diskMs = (wt.lastActivityEpoch ?? 0) * 1000;
          const best = Math.max(observedMs, diskMs);
          return best > 0 && nowSec * 1000 - best <= 180_000;
        };
        const activeWtObj =
          currentProjectTab.kind === "worktree"
            ? projectWorktrees.find(
                (w) => normalizeProjectKey(w.path) === normalizeProjectKey(currentProjectTab.path)
              ) ?? null
            : projectWorktrees.find((w) => w.isMain) ?? null;
        const matchingPr =
          summary?.headRef
            ? activePrList.find((p) => p.headRef === summary.headRef) ?? null
            : null;
        if (activeView === "live") {
          return (
            <LiveWorkspace
              projectRoot={activeProjectRoot}
              summary={summary}
              worktrees={projectWorktrees}
              allBranches={summary?.localBranches ?? []}
              currentTab={currentProjectTab}
              liveActivityByWorktree={liveActivityByWorktree}
              workingTree={workingTree}
              selectedFile={selectedWorkingFile}
              activeDiff={activeWorkingDiff}
              activeImage={activeImageDiff}
              selectedCommitOid={selectedCommitOid}
              commitDetail={commitDetail}
              commitFileDiff={commitFileDiff}
              branchNetSummary={branchNetSummary}
              branchFileDiff={branchFileDiff}
              liveSummaryMode={liveSummaryMode}
              diffViewMode={diffViewMode}
              zenDiff={zenDiff}
              isLive={Boolean(activeWtObj && isWtLiveTop(activeWtObj))}
              latestRows={layout?.rows ?? []}
              liveEvents={liveEvents}
              matchingPr={matchingPr}
              activeWorktree={activeWtObj}
              onSelectTab={selectProjectTab}
              onCheckoutBranch={(branchName) =>
                summary && void runMutation(() => checkoutBranch(summary.rootPath, branchName))
              }
              onSelectFile={(file) => {
                selectWorkingFile(file);
                if (summary) void loadWorkingDiff(summary.rootPath, file);
              }}
              onChangeSummaryMode={setLiveSummaryMode}
              onSelectBranchFile={(filePath) => {
                if (!summary || !branchNetSummary) return;
                const seq = ++branchDiffSeqRef.current;
                void getRangeFileDiff(
                  summary.rootPath,
                  branchNetSummary.baseOid,
                  branchNetSummary.headOid,
                  filePath
                )
                  .then((res) => {
                    if (branchDiffSeqRef.current === seq) setBranchFileDiff(res.diff, res.commandEvent);
                  })
                  .catch((err) => setError(String(err)));
              }}
              onSelectCommit={(oid) => {
                setLiveSummaryMode("perCommit");
                selectCommit(oid);
              }}
              onSelectCommitFile={(oid, filePath) => {
                if (!summary) return;
                inspectCommitFileSafe(summary.rootPath, oid, filePath);
              }}
              onOpenCommitFileFullModal={(oid, filePath) => openFullFileModal(oid, filePath)}
              onOpenCommitFileContextMenu={(e, oid, filePath) => {
                e.preventDefault();
                e.stopPropagation();
                const left = Math.max(8, Math.min(e.clientX, window.innerWidth - 250));
                const top = Math.max(8, Math.min(e.clientY + 4, window.innerHeight - 130));
                setCommitFileCtxMenu({ oid, filePath, top, left });
              }}
              onStageFile={(path) => summary && void runMutation(() => stageFiles(summary.rootPath, [path]))}
              onOpenTerminal={(p) =>
                void openExternalApp(p, settings.preferredTerminal)
                  .then((msg) => showToast("info", msg))
                  .catch((err) => setError(String(err)))
              }
              onOpenStaging={() => setActiveView("staging")}
              onOpenPr={(num) => activeProjectRoot && selectProjectTab(activeProjectRoot, { kind: "pr", number: num })}
              onJumpWorktree={(ev) => {
                const targetProj = ev.projectRoot || activeProjectRoot;
                if (targetProj) {
                  selectProjectTab(
                    targetProj,
                    ev.isMain ? { kind: "main" } : { kind: "worktree", path: ev.worktreePath }
                  );
                }
              }}
              onModeChange={setDiffViewMode}
              onToggleZen={toggleZenDiff}
            />
          );
        }
        if (activeView === "constellation") {
          const projectStacks = activeKey ? stackBranchesByProject[activeKey] ?? [] : [];
          return (
            <ConstellationCanvas
              summary={summary}
              layout={layout}
              worktrees={projectWorktrees}
              prs={activePrList}
              stacks={projectStacks}
              stashes={stashes}
              liveActivityByWorktree={liveActivityByWorktree}
              commitDetail={commitDetail}
              onRefresh={() => {
                if (activeProjectRoot) {
                  void loadRepo(summary?.rootPath ?? activeProjectRoot, undefined, true, null, true);
                  void refreshProjectWorktrees(activeProjectRoot);
                  void refreshProjectStacks(activeProjectRoot);
                  void refreshProjectPrs(activeProjectRoot);
                }
              }}
              onFocusWorktree={(wtPath, isMain, view) => {
                if (activeProjectRoot) {
                  selectProjectTab(
                    activeProjectRoot,
                    isMain ? { kind: "main" } : { kind: "worktree", path: wtPath }
                  );
                }
                setActiveView(view);
              }}
              onOpenTerminal={(p) =>
                void openExternalApp(p, settings.preferredTerminal)
                  .then((msg) => showToast("info", msg))
                  .catch((err) => setError(String(err)))
              }
              onCheckoutBranch={(branchName) =>
                summary && void runMutation(() => checkoutBranch(summary.rootPath, branchName))
              }
              onSpawnWorktree={(branchName) => {
                if (!activeProjectRoot) return;
                const slug = branchName.replace(/[^a-zA-Z0-9_-]+/g, "-") || "wt";
                const wtPath = `${activeProjectRoot}-${slug}`;
                void runMutation(() => addWorktree(activeProjectRoot, wtPath, branchName, false, null)).then((ok) => {
                  if (ok) void refreshProjectWorktrees(activeProjectRoot);
                });
              }}
              onOpenPrTab={(num) =>
                activeProjectRoot && selectProjectTab(activeProjectRoot, { kind: "pr", number: num })
              }
              onOpenPrWorktree={(pr) => {
                if (!activeProjectRoot) return;
                const slug = pr.headRef.replace(/[^a-zA-Z0-9_-]+/g, "-") || "pr";
                const wtPath = `${activeProjectRoot}-pr-${pr.number}-${slug}`;
                void runMutation(() =>
                  openPrWorktree(activeProjectRoot, pr.number, pr.headRef, wtPath)
                ).then((ok) => {
                  if (ok) void refreshProjectWorktrees(activeProjectRoot);
                });
              }}
              onSelectCommit={(oid) => selectCommit(oid)}
              onCherryPick={(oid) =>
                summary && void runMutation(() => cherryPickCommit(summary.rootPath, oid))
              }
              onRevertCommit={(oid) =>
                summary && void runMutation(() => revertCommit(summary.rootPath, oid))
              }
              onOpenHistoryCommit={(oid) => {
                selectCommit(oid);
                setActiveView("history");
              }}
              onApplyStash={(ref) =>
                summary && void runMutation(() => applyStash(summary.rootPath, ref, true))
              }
              onDropStash={(ref) => void dropStashWithConfirm(ref)}
              onFetchRemotes={() =>
                summary && void runMutation(() => fetchRemote(summary.rootPath, null))
              }
            />
          );
        }
        return (
        <div className={`main-workspace ${zenDiff ? "zen-inspector" : !inspectorVisible ? "no-inspector" : ""}`}>
          {!zenDiff && (() => {
            const wtByBranch = new Map(
              linkedWorktrees
                .filter((w) => Boolean(w.branch))
                .map((w) => [w.branch as string, w])
            );
            const allBranches = summary?.localBranches ?? [];
            const q = branchFilter.trim().toLowerCase();
            const isWtLive = isWtLiveTop;
            const liveWtCount = projectWorktrees.filter(isWtLive).length;
            const filteredWts = projectWorktrees
              .filter(
                (w) =>
                  !q ||
                  (w.branch ?? "").toLowerCase().includes(q) ||
                  w.path.toLowerCase().includes(q)
              )
              .sort((a, b) => {
                const aLive = isWtLive(a);
                const bLive = isWtLive(b);
                if (aLive !== bLive) return aLive ? -1 : 1;
                if (a.isMain !== b.isMain) return a.isMain ? -1 : 1;
                return (a.branch ?? a.path).localeCompare(b.branch ?? b.path);
              });
            const sortedBranches = allBranches
              .filter((b) => !q || b.name.toLowerCase().includes(q))
              .sort((a, b) => {
                if (a.isHead !== b.isHead) return a.isHead ? -1 : 1;
                const aWt = wtByBranch.has(a.name);
                const bWt = wtByBranch.has(b.name);
                if (aWt !== bWt) return aWt ? -1 : 1;
                return a.name.localeCompare(b.name);
              });

            return (
            <aside className="sidebar">
              {(allBranches.length + linkedWorktrees.length) > 6 && (
                <div className="projects-search-wrap" style={{ margin: 0 }}>
                  <Search size={11} color="var(--text-muted)" />
                  <input
                    className="projects-search-input"
                    aria-label="Filter branches and worktrees"
                    placeholder="Filter branches & worktrees..."
                    value={branchFilter}
                    onChange={(e) => setBranchFilter(e.target.value)}
                  />
                </div>
              )}

              {activeProjectRoot && projectWorktrees.length > 1 && (
                <div>
                  <div
                    className="section-header"
                    style={{ cursor: "pointer" }}
                    {...clickable(() => setWorktreesExpanded((v) => !v))}
                    aria-expanded={Boolean(worktreesExpanded || q)}
                  >
                    <span style={{ display: "inline-flex", alignItems: "center", gap: 4 }}>
                      {worktreesExpanded || q ? <ChevronDown size={11} /> : <ChevronRight size={11} />} Worktrees ({projectWorktrees.length})
                    </span>
                    {liveWtCount > 0 && (
                      <span className="badge badge-emerald">{liveWtCount} LIVE</span>
                    )}
                  </div>
                  {(worktreesExpanded || q) && (
                    <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                      {filteredWts.map((wt) => {
                        const isSelected = wt.isMain
                          ? currentProjectTab.kind === "main"
                          : currentProjectTab.kind === "worktree" &&
                            normalizeProjectKey(currentProjectTab.path) ===
                              normalizeProjectKey(wt.path);
                        const wtLabel =
                          wt.branch ??
                          wt.path.replace(/\\/g, "/").split("/").filter(Boolean).pop() ??
                          wt.path;
                        const live = isWtLive(wt);
                        return (
                          <div
                            key={wt.path}
                            className={`list-item ${isSelected ? "active" : ""} ${live ? "live-lit" : ""}`}
                            title={wt.path}
                            {...clickable(() =>
                              selectProjectTab(
                                activeProjectRoot,
                                wt.isMain ? { kind: "main" } : { kind: "worktree", path: wt.path }
                              )
                            )}
                          >
                            <span style={{ display: "flex", alignItems: "center", gap: 6, overflow: "hidden", textOverflow: "ellipsis" }}>
                              {live ? (
                                <span className="pr-check-dot" style={{ background: "var(--accent-emerald)" }} />
                              ) : (
                                <Layers size={11} color={wt.isMain ? "var(--accent-coral)" : "var(--accent-violet)"} />
                              )}
                              <span style={{ overflow: "hidden", textOverflow: "ellipsis", fontWeight: live ? 700 : undefined }}>{wtLabel}</span>
                            </span>
                            <div style={{ display: "flex", alignItems: "center", gap: 4, flexShrink: 0 }}>
                              {(wt.dirtyCount ?? 0) > 0 && (
                                <span className="badge badge-coral">{wt.dirtyCount}M</span>
                              )}
                              {live ? (
                                <span className="badge badge-emerald">LIVE</span>
                              ) : (
                                <>
                                  {(() => {
                                    const wtMs = Math.max(
                                      liveActivityByWorktree[normalizeProjectKey(wt.path)] ?? 0,
                                      (wt.lastActivityEpoch ?? 0) * 1000
                                    );
                                    if (wtMs <= 0) return null;
                                    const diff = Math.max(0, Math.floor((Date.now() - wtMs) / 1000));
                                    const el =
                                      diff < 60
                                        ? `${diff}s`
                                        : diff < 3600
                                          ? `${Math.floor(diff / 60)}m`
                                          : diff < 86400
                                            ? `${Math.floor(diff / 3600)}h`
                                            : `${Math.floor(diff / 86400)}d`;
                                    return (
                                      <span className="mono" style={{ fontSize: 9.5, color: "var(--text-muted)" }}>
                                        {el}
                                      </span>
                                    );
                                  })()}
                                  <span className={`badge ${wt.isMain ? "badge-coral" : "badge-violet"}`}>
                                    {wt.isMain ? "MAIN" : wt.branch ? "WT" : "DETACHED"}
                                  </span>
                                </>
                              )}
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  )}
                </div>
              )}

              <div>
                <div className="section-header">
                  <span>Local Branches ({allBranches.length})</span>
                  <button className="btn-icon" title="New Branch" aria-label="New Branch" onClick={() => setNewBranchOpen((v) => !v)}>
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
                  {sortedBranches.map((b) => {
                    const linkedWt = wtByBranch.get(b.name);
                    const isBranchLive = Boolean(linkedWt && isWtLive(linkedWt));
                    return (
                    <div
                      key={b.fullName}
                      className={`list-item ${b.isHead ? "active" : ""} ${isBranchLive ? "live-lit" : ""}`}
                      title={
                        linkedWt
                          ? `Checked out in worktree ${linkedWt.path} — Click to switch`
                          : b.isHead
                            ? `Current branch (${b.name})`
                            : `Click to checkout ${b.name}`
                      }
                      {...clickable(() => {
                        if (b.isHead) return;
                        if (linkedWt && activeProjectRoot) {
                          selectProjectTab(activeProjectRoot, { kind: "worktree", path: linkedWt.path });
                        } else if (summary) {
                          void runMutation(() => checkoutBranch(summary.rootPath, b.name));
                        }
                      })}
                    >
                      <span style={{ display: "flex", alignItems: "center", gap: 6, overflow: "hidden", textOverflow: "ellipsis" }}>
                        {linkedWt ? (
                          <Layers size={11} color="var(--accent-violet)" />
                        ) : (
                          <GitBranch size={12} />
                        )}
                        <span style={{ overflow: "hidden", textOverflow: "ellipsis" }}>{b.name}</span>
                      </span>
                      <div style={{ display: "flex", alignItems: "center", gap: 4, flexShrink: 0 }}>
                        {b.isHead ? (
                          <span className="badge badge-coral">HEAD</span>
                        ) : linkedWt ? (
                          <span className="badge badge-violet">WT</span>
                        ) : (
                          <>
                            {activeProjectRoot && (
                              <button
                                className="btn-icon"
                                title={`Open ${b.name} in New Worktree`}
                                onClick={(e) => {
                                  e.stopPropagation();
                                  const slug = b.name.replace(/[^a-zA-Z0-9_-]+/g, "-").replace(/^-+|-+$/g, "") || "wt";
                                  const wtPath = `${activeProjectRoot}-${slug}`;
                                  void runMutation(() => addWorktree(activeProjectRoot, wtPath, b.name, false, null)).then(async (ok) => {
                                    if (ok) {
                                      await refreshProjectWorktrees(activeProjectRoot);
                                      selectProjectTab(activeProjectRoot, { kind: "worktree", path: wtPath });
                                    }
                                  });
                                }}
                              >
                                <Layers size={11} color="var(--accent-violet)" />
                              </button>
                            )}
                            <button
                              className="btn-icon"
                              aria-label={`Merge ${b.name}`}
                              title={`Merge ${b.name} into ${summary?.headRef ?? "HEAD"}`}
                              onClick={(e) => {
                                e.stopPropagation();
                                void mergeWithConfirm(b.name, summary?.headRef ?? "the current commit", false);
                              }}
                            >
                              <GitMerge size={12} />
                            </button>
                            <button
                              className="btn-icon danger"
                              aria-label={`Delete branch ${b.name}`}
                              title={`Delete ${b.name}`}
                              onClick={(e) => {
                                e.stopPropagation();
                                if (!summary) return;
                                void confirmAction({
                                  title: `Delete branch ${b.name}?`,
                                  message:
                                    "Only the local branch is deleted. Git refuses if it has commits that are not merged yet.",
                                  confirmLabel: "Delete branch",
                                  danger: true,
                                }).then((ok) => {
                                  if (ok) void runMutation(() => deleteBranch(summary.rootPath, b.name, false));
                                });
                              }}
                            >
                              <Trash2 size={12} />
                            </button>
                          </>
                        )}
                      </div>
                    </div>
                  );
                  })}
                </div>
              </div>

              <div>
                <div className="section-header">
                  <span>Stashes ({stashes.length})</span>
                  <button className="btn-icon" title="Create Stash" aria-label="Create Stash" onClick={() => setNewStashOpen((v) => !v)}>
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
                        <button
                          className="btn-icon"
                          title={`Pop ${s.reference}`}
                          onClick={() => summary && void runMutation(() => applyStash(summary.rootPath, s.reference, true))}
                        >
                          <RotateCcw size={12} />
                        </button>
                        <button
                          className="btn-icon danger"
                          title={`Drop ${s.reference}`}
                          onClick={() => void dropStashWithConfirm(s.reference)}
                        >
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
                  <button className="btn-icon" title="Tag selected commit" aria-label="Tag selected commit" onClick={() => setNewTagOpen((v) => !v)}>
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
                  {visibleTags.map((t) => (
                    <div key={t.name} className="list-item">
                      <span style={{ display: "flex", alignItems: "center", gap: 6 }}>
                        <Tag size={12} /> {t.name}
                      </span>
                      <button
                        className="btn-icon danger"
                        title={`Delete tag ${t.name}`}
                        aria-label={`Delete tag ${t.name}`}
                        onClick={() => {
                          if (!summary) return;
                          void confirmAction({
                            title: `Delete tag ${t.name}?`,
                            message: "Only the local tag is deleted. A copy on the remote stays.",
                            confirmLabel: "Delete tag",
                            danger: true,
                          }).then((ok) => {
                            if (ok) void runMutation(() => deleteTag(summary.rootPath, t.name));
                          });
                        }}
                      >
                        <Trash2 size={12} />
                      </button>
                    </div>
                  ))}
                  {(summary?.tags.length ?? 0) > TAGS_SHOWN && (
                    <button className="btn btn-sm" onClick={() => setAllTagsShown((v) => !v)}>
                      {allTagsShown ? "Show fewer tags" : `Show all ${summary?.tags.length} tags`}
                    </button>
                  )}
                </div>
              </div>
            </aside>
            );
          })()}

          {!zenDiff && (
                <main className="canvas-pane">
                  <div className="canvas-toolbar">
                    <div style={{ display: "flex", alignItems: "center", flexWrap: "wrap", gap: 8, minWidth: 0 }}>
                      <GitBranch size={14} color="var(--accent-coral)" />
                      <strong style={{ whiteSpace: "nowrap" }}>Git History</strong>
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
                      <div className="mode-tabs" style={{ padding: 1 }} title="Graph Ref Scope">
                        {(["current", "local", "all"] as const).map((sc) => (
                          <button
                            key={sc}
                            className={`mode-tab ${graphScope === sc ? "active" : ""}`}
                            style={{ padding: "3px 8px", fontSize: 11, textTransform: "capitalize" }}
                            onClick={() => {
                              setGraphScope(sc);
                              if (summary) void loadRepo(summary.rootPath, undefined, true);
                            }}
                          >
                            {sc}
                          </button>
                        ))}
                      </div>
                      {layout && (
                        <span className="badge badge-violet" style={{ whiteSpace: "nowrap" }}>
                          {filteredRows.length} commits
                        </span>
                      )}
                    </div>

                    <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
                      <Search size={13} color="var(--text-muted)" />
                      <input
                        className="repo-input"
                        style={{ width: 170, padding: "4px 8px", fontSize: 11 }}
                        aria-label="Filter commits"
                        placeholder="Filter commits..."
                        value={searchQuery}
                        onChange={(e) => setSearchQuery(e.target.value)}
                      />
                      <button
                        className={`btn-icon ${inspectorVisible ? "btn-active" : ""}`}
                        title={inspectorVisible ? "Hide Commit Inspector" : "Show Commit Inspector"}
                        aria-label={inspectorVisible ? "Hide Commit Inspector" : "Show Commit Inspector"}
                        onClick={toggleInspectorVisible}
                      >
                        <PanelRight size={14} />
                      </button>
                    </div>
                  </div>

                  {ghostTargetOid && dryRunPreview && (
                    <div className="ghost-hud">
                      <Sparkles size={14} color="var(--accent-violet)" />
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
                    {layout && filteredRows.length === 0 ? (
                      <div className="diff-empty">
                        {searchQuery.trim()
                          ? `No loaded commit matches "${searchQuery.trim()}".`
                          : "This repository has no commits yet."}
                      </div>
                    ) : layout ? (
                      <ConstellationGraph
                        layout={layout}
                        filteredRows={filteredRows}
                        macroCapsules={macroCapsules}
                        zoomOrbit={zoomOrbit}
                        expandedCapsuleIds={expandedCapsuleIds}
                        isFiltered={searchQuery.trim().length > 0}
                        selectedOid={selectedCommitOid}
                        ghostTargetOid={ghostTargetOid}
                        worktreeOids={wtOids}
                        onSelect={(oid) => {
                          selectCommit(oid);
                          if (!inspectorVisible) toggleInspectorVisible();
                        }}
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
                        Loading history...
                      </div>
                    ) : (
                      <div style={{ padding: 24, color: "var(--text-muted)" }}>
                        Choose a project on the left, or enter a repository path above, to see its history.
                      </div>
                    )}
                  </div>
                </main>
              )}

              {(inspectorVisible || zenDiff) && (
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
                  {commitDetail &&
                    commitDetail.commit.oid === selectedRow.commit.oid &&
                    commitDetail.body && (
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

                  {commitDetail &&
                    commitDetail.commit.oid === selectedRow.commit.oid &&
                    commitDetail.files.length > 0 && (
                    <div style={{ marginTop: 6, borderTop: "1px solid var(--border-subtle)", paddingTop: 6 }}>
                      <div className="section-header" style={{ marginBottom: 4 }}>
                        <span>Changed Files ({commitDetail.files.length})</span>
                        <span style={{ fontSize: 10, color: "var(--text-muted)", fontWeight: 400 }}>
                          Double-click for full file
                        </span>
                      </div>
                      <div style={{ maxHeight: 150, overflowY: "auto", display: "flex", flexDirection: "column", gap: 2 }}>
                        {commitDetail.files.map((f) => (
                          <div
                            key={f.path}
                            className={`list-item ${commitFileDiff?.path === f.path ? "active" : ""}`}
                            title="Click to inspect diff · Double-click or right-click for full file"
                            {...clickable(() => {
                              if (!summary) return;
                              inspectCommitFileSafe(summary.rootPath, selectedRow.commit.oid, f.path);
                            })}
                            onDoubleClick={(e) => {
                              e.stopPropagation();
                              openFullFileModal(selectedRow.commit.oid, f.path);
                            }}
                            onContextMenu={(e) => {
                              e.preventDefault();
                              e.stopPropagation();
                              const left = Math.max(8, Math.min(e.clientX, window.innerWidth - 250));
                              const top = Math.max(8, Math.min(e.clientY + 4, window.innerHeight - 130));
                              setCommitFileCtxMenu({
                                oid: selectedRow.commit.oid,
                                filePath: f.path,
                                top,
                                left,
                              });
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

            {commitFileDiff &&
              commitDetail &&
              commitDetail.commit.oid === selectedRow?.commit.oid &&
              commitDetail.files.some((f) => f.path === commitFileDiff.path) && (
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
                  <span>Merge Preview</span>
                  <Sparkles size={12} color="var(--accent-violet)" />
                </div>
                <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
                  <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 6 }}>
                    <input className="repo-input" value={baseRef} onChange={(e) => setBaseRef(e.target.value)} placeholder="Base ref" aria-label="Branch to merge into" />
                    <input className="repo-input" value={headRef} onChange={(e) => setHeadRef(e.target.value)} placeholder="Merge ref" aria-label="Branch to merge" />
                  </div>
                  <button className="btn btn-primary" onClick={() => void handleDryRun()} disabled={!summary || loading}>
                    <GitMerge size={14} /> Preview Merge
                  </button>
                  {dryRunPreview && !ghostTargetOid && (
                    <div style={{ padding: 8, borderRadius: 8, background: "var(--bg-obsidian)", border: "1px solid var(--border-subtle)", fontSize: 12 }}>
                      {dryRunPreview.outcome.kind === "cleanMerge" && (
                        <div style={{ color: "var(--accent-emerald)" }}>
                          Clean merge ({dryRunPreview.durationMs}ms) · tree <span className="mono">{dryRunPreview.outcome.treeOid.slice(0, 10)}</span>
                        </div>
                      )}
                      {dryRunPreview.outcome.kind === "conflicts" && (
                        <div style={{ color: "var(--danger-text)" }}>
                          {dryRunPreview.outcome.conflictedPaths.length} conflicts ({dryRunPreview.durationMs}ms):{" "}
                          <span className="mono">{dryRunPreview.outcome.conflictedPaths.join(", ")}</span>
                        </div>
                      )}
                      {dryRunPreview.outcome.kind === "unsupported" && <div style={{ color: "var(--accent-amber)" }}>{dryRunPreview.outcome.reason}</div>}
                      {dryRunPreview.outcome.kind === "error" && <div style={{ color: "var(--danger-text)" }}>{dryRunPreview.outcome.message}</div>}
                    </div>
                  )}
                </div>
              </div>
            )}
          </aside>
              )}
        </div>
        );
      })()}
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
          onCapture={saveCheckpoint}
          onRestore={async (snapshotId) => {
            if (!summary) return;
            const ok = await runMutation(() => restoreSnapshot(summary.rootPath, snapshotId));
            if (ok) setTimeMachineOpen(false);
          }}
        />
      )}

      {commandPaletteOpen && <CommandPalette actions={paletteActions} onClose={() => setCommandPaletteOpen(false)} />}

      {cloneInitOpen && (
        <CloneInitModal
          defaultParentDir={settings.workspaceFolders[0]?.path ?? settings.workspacePath}
          loading={loading}
          onClose={() => setCloneInitOpen(false)}
          onClone={(url, destination) => createRepository(() => cloneRepo(url, destination), destination)}
          onInit={(path) => createRepository(() => initRepo(path), path)}
        />
      )}

      {commitFileCtxMenu && (
          <div
            ref={commitFileCtxRef}
            className="ctx-menu-popup"
            style={{ top: commitFileCtxMenu.top, left: commitFileCtxMenu.left }}
            onContextMenu={(e) => e.preventDefault()}
          >
            <button
              type="button"
              className="ctx-menu-item"
              onClick={() =>
                openFullFileModal(commitFileCtxMenu.oid, commitFileCtxMenu.filePath)
              }
            >
              View Full File with Changes...
            </button>
            <button
              type="button"
              className="ctx-menu-item"
              onClick={() => {
                const { oid, filePath } = commitFileCtxMenu;
                setCommitFileCtxMenu(null);
                if (!summary) return;
                inspectCommitFileSafe(summary.rootPath, oid, filePath);
              }}
            >
              Inspect Diff in Side Panel
            </button>
            <div style={{ height: 1, background: "var(--border-subtle)", margin: "4px 0" }} />
            <button
              type="button"
              className="ctx-menu-item"
              onClick={() => {
                void navigator.clipboard?.writeText(commitFileCtxMenu.filePath);
                setCommitFileCtxMenu(null);
              }}
            >
              Copy File Path
            </button>
          </div>
      )}

      {fullFileModal && (
        <FullFileDiffModal
          filePath={fullFileModal.filePath}
          oid={fullFileModal.oid}
          diff={fullFileModal.diff}
          loading={fullFileModal.loading}
          error={fullFileModal.error}
          mode={diffViewMode}
          onModeChange={setDiffViewMode}
          onClose={() => setFullFileModal(null)}
        />
      )}

      <ConfirmDialog />
    </div>
  );
}

export default App;
