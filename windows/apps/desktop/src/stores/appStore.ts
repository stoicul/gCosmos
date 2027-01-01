import { create } from "zustand";
import {
  saveAppSettings,
  setWindowAppearance,
  updaterAppVersion,
  updaterCheck,
  updaterInstallAndRestart,
} from "../bridge/gcosmosBridge";
import type {
  ActiveOperation,
  AmbientEffect,
  AppSettings,
  BranchNetSummary,
  CommitDetail,
  DoctorReport,
  DryRunPreview,
  FileDiff,
  ForgePullRequest,
  GitCommandEvent,
  GraphLayout,
  GraphScope,
  ImageDiffData,
  LiveActivityEvent,
  LiveEventKind,
  MacroCapsule,
  PrDetail,
  ProjectAppearanceOverride,
  ProjectTabRef,
  RepoSummary,
  SnapshotEntry,
  StackBranchNode,
  StagingLane,
  StashEntry,
  UpdateStatus,
  WorkingTreeFile,
  WorkspaceFolder,
  WorktreeInfo,
  ZoomOrbit,
} from "../bridge/types";
import { getAmbientModeSpec, normalizeProjectKey } from "../features/settings/themes";

export type ActiveView =
  | "live"
  | "history"
  | "constellation"
  | "staging"
  | "conflicts"
  | "rebase"
  | "orbit"
  | "explore";
export type DiffViewMode = "unified" | "split";
export type LiveSummaryMode = "overall" | "perCommit";
export type SettingsTab = "appearance" | "projects" | "git";

export interface ToastNotice {
  id: number;
  kind: "success" | "error" | "info";
  message: string;
}

export const DEFAULT_APP_SETTINGS: AppSettings = {
  theme: "gcosmos-obsidian",
  accentColor: null,
  surfaceOpacity: 1.0,
  backdropEffect: "none",
  translucentChrome: false,
  ambientEffect: "none",
  ambientEffectIntensity: 0.55,
  monoFontSize: 12,
  workspacePath: "D:\\development",
  workspaceFolders: [
    {
      id: "space-default",
      name: "development",
      path: "D:\\development",
      maxDepth: 3,
      isCollapsed: false,
    },
  ],
  commitLimit: 300,
  autoLoadPrsAndWorktrees: true,
  autoFetchMinutes: 0,
  defaultPullRebase: false,
  defaultDiffMode: "unified",
  preferredTerminal: "tcosmos",
  sidebarCollapsed: false,
  liveFollowEnabled: true,
  graphScope: "local",
  zoomOrbit: "standard",
  inspectorVisible: true,
  lastProjectRoot: null,
  projectAppearances: {},
};

interface AppState {
  workspacePath: string;
  repoInput: string;
  workspaceRepos: RepoSummary[];
  reposByFolderId: Record<string, RepoSummary[]>;
  summary: RepoSummary | null;
  layout: GraphLayout | null;
  macroCapsules: MacroCapsule[];
  workingTree: WorkingTreeFile[];
  stashes: StashEntry[];
  lanes: StagingLane[];
  snapshots: SnapshotEntry[];
  activeOperation: ActiveOperation;
  conflictedFiles: string[];
  forgePrs: ForgePullRequest[];

  // Settings & Appearance
  settings: AppSettings;
  settingsOpen: boolean;
  settingsInitialTab: SettingsTab;
  settingsFocusProject: string | null;

  // Persistent Left Projects Sidebar + Per-Project Worktree & PR Tabs
  activeProjectRoot: string | null;
  worktreesByProject: Record<string, WorktreeInfo[]>;
  stackBranchesByProject: Record<string, StackBranchNode[]>;
  prsByProject: Record<string, ForgePullRequest[]>;
  prLoadingByProject: Record<string, boolean>;
  prErrorByProject: Record<string, string | null>;
  activeTabByProject: Record<string, ProjectTabRef>;
  closedPrNumbersByProject: Record<string, number[]>;
  activePrDetail: PrDetail | null;
  activePrFileDiff: FileDiff | null;
  prDetailLoading: boolean;

  activeView: ActiveView;
  graphScope: GraphScope;
  inspectorVisible: boolean;
  zoomOrbit: ZoomOrbit;
  expandedCapsuleIds: string[];
  searchQuery: string;
  diffViewMode: DiffViewMode;
  zenDiff: boolean;

  selectedCommitOid: string | null;
  commitDetail: CommitDetail | null;
  commitFileDiff: FileDiff | null;
  branchNetSummary: BranchNetSummary | null;
  branchFileDiff: FileDiff | null;
  liveSummaryMode: LiveSummaryMode;

  selectedWorkingFile: WorkingTreeFile | null;
  activeWorkingDiff: FileDiff | null;
  activeImageDiff: ImageDiffData | null;

  dryRunPreview: DryRunPreview | null;
  ghostTargetOid: string | null;
  doctorReport: DoctorReport | null;
  doctorOpen: boolean;
  timeMachineOpen: boolean;
  exposeOpen: boolean;
  commandPaletteOpen: boolean;
  cloneInitOpen: boolean;
  tapeExpanded: boolean;
  commandEvents: GitCommandEvent[];
  toast: ToastNotice | null;
  loading: boolean;
  error: string | null;
  appVersion: string;
  updateStatus: UpdateStatus;
  liveFollowEnabled: boolean;
  showOlderInLive: boolean;
  liveCheckoutsExpanded: boolean;
  liveActivityByProject: Record<string, number>;
  liveActivityByWorktree: Record<string, number>;
  liveActivityByFile: Record<string, number>;
  liveEvents: LiveActivityEvent[];
  recentActivityTarget: {
    projectRoot: string;
    projectName?: string;
    worktreePath: string;
    label: string;
    isMain: boolean;
    observedAt?: number;
  } | null;

  setRepoInput: (path: string) => void;
  setWorkspacePath: (path: string) => void;
  setWorkspaceRepos: (repos: RepoSummary[]) => void;
  setReposByFolderId: (map: Record<string, RepoSummary[]>) => void;
  addWorkspaceFolder: (path: string, name?: string, maxDepth?: number) => void;
  removeWorkspaceFolder: (id: string) => void;
  toggleWorkspaceFolderCollapsed: (id: string) => void;
  updateWorkspaceFolder: (
    id: string,
    patch: Partial<Pick<WorkspaceFolder, "name" | "maxDepth">>
  ) => void;
  hydrateAppVersion: () => Promise<void>;
  setUpdateStatus: (status: UpdateStatus) => void;
  setLiveFollowEnabled: (enabled: boolean) => void;
  setShowOlderInLive: (show: boolean) => void;
  setLiveCheckoutsExpanded: (expanded: boolean) => void;
  markProjectLive: (projectRoot: string, timestampMs?: number) => void;
  markWorktreeLive: (worktreePath: string, timestampMs?: number) => void;
  markFileLive: (checkoutRoot: string, filePath: string, timestampMs?: number) => void;
  pushLiveEvent: (
    kind: LiveEventKind,
    worktreeLabel: string,
    worktreePath: string,
    isMain: boolean,
    summary: string,
    projectRoot?: string,
    projectName?: string
  ) => void;
  setRecentActivityTarget: (
    target: {
      projectRoot: string;
      projectName?: string;
      worktreePath: string;
      label: string;
      isMain: boolean;
      observedAt?: number;
    } | null
  ) => void;
  checkForUpdates: (manual?: boolean) => Promise<void>;
  installAvailableUpdate: () => Promise<void>;
  setActiveView: (view: ActiveView) => void;
  setGraphScope: (scope: GraphScope) => void;
  toggleInspectorVisible: () => void;
  setZoomOrbit: (orbit: ZoomOrbit) => void;
  toggleCapsuleExpanded: (id: string) => void;
  setSearchQuery: (q: string) => void;
  setDiffViewMode: (mode: DiffViewMode) => void;
  toggleZenDiff: () => void;
  setObservatoryData: (
    summary: RepoSummary,
    layout: GraphLayout,
    macroCapsules: MacroCapsule[],
    workingTree: WorkingTreeFile[],
    stashes: StashEntry[],
    lanes: StagingLane[],
    snapshots: SnapshotEntry[],
    activeOperation: ActiveOperation,
    conflictedFiles: string[],
    events: GitCommandEvent[]
  ) => void;
  setLanes: (lanes: StagingLane[]) => void;
  setSnapshots: (snapshots: SnapshotEntry[]) => void;
  setForgePrs: (prs: ForgePullRequest[]) => void;
  selectCommit: (oid: string | null) => void;
  setCommitDetail: (detail: CommitDetail | null, event?: GitCommandEvent) => void;
  setCommitFileDiff: (diff: FileDiff | null, event?: GitCommandEvent) => void;
  setBranchNetSummary: (net: BranchNetSummary | null) => void;
  setBranchFileDiff: (diff: FileDiff | null, event?: GitCommandEvent) => void;
  setLiveSummaryMode: (mode: LiveSummaryMode) => void;
  selectWorkingFile: (file: WorkingTreeFile | null) => void;
  setActiveWorkingDiff: (diff: FileDiff | null, event?: GitCommandEvent) => void;
  setActiveImageDiff: (img: ImageDiffData | null) => void;
  setDryRunPreview: (preview: DryRunPreview | null, event?: GitCommandEvent) => void;
  setGhostTargetOid: (oid: string | null) => void;
  setDoctorReport: (report: DoctorReport) => void;
  setDoctorOpen: (open: boolean) => void;
  setTimeMachineOpen: (open: boolean) => void;
  setExposeOpen: (open: boolean) => void;
  setCommandPaletteOpen: (open: boolean) => void;
  setCloneInitOpen: (open: boolean) => void;
  toggleTape: () => void;
  appendCommandEvent: (event: GitCommandEvent) => void;
  showToast: (kind: ToastNotice["kind"], message: string) => void;
  setLoading: (loading: boolean) => void;
  setError: (error: string | null) => void;

  // Settings & Project Tab Actions
  hydrateSettings: (settings: AppSettings) => void;
  updateSettings: (patch: Partial<AppSettings>) => void;
  setProjectAppearance: (
    projectPath: string,
    patch: Partial<ProjectAppearanceOverride> | null
  ) => void;
  applyAmbientMode: (modeId: AmbientEffect, applyPreset?: boolean) => void;
  applyWinterPreset: (enabled: boolean) => void;
  setSettingsOpen: (open: boolean, tab?: SettingsTab, focusProject?: string | null) => void;
  toggleSidebarCollapsed: () => void;
  setActiveProjectRoot: (root: string | null) => void;
  setProjectWorktrees: (projectRoot: string, worktrees: WorktreeInfo[]) => void;
  setProjectStacks: (projectRoot: string, stacks: StackBranchNode[]) => void;
  setProjectPrs: (projectRoot: string, prs: ForgePullRequest[]) => void;
  setProjectPrLoading: (projectRoot: string, loading: boolean) => void;
  setProjectPrError: (projectRoot: string, err: string | null) => void;
  setActiveProjectTab: (projectRoot: string, tab: ProjectTabRef) => void;
  closePrTab: (projectRoot: string, prNumber: number) => void;
  reopenAllPrTabs: (projectRoot: string) => void;
  setActivePrDetail: (detail: PrDetail | null) => void;
  setActivePrFileDiff: (diff: FileDiff | null, event?: GitCommandEvent) => void;
  setPrDetailLoading: (loading: boolean) => void;
}

let toastCounter = 1;

export const useAppStore = create<AppState>((set, get) => ({
  workspacePath: DEFAULT_APP_SETTINGS.workspacePath,
  repoInput: "D:\\development\\tCosmos",
  workspaceRepos: [],
  reposByFolderId: {},
  summary: null,
  layout: null,
  macroCapsules: [],
  workingTree: [],
  stashes: [],
  lanes: [],
  snapshots: [],
  activeOperation: "none",
  conflictedFiles: [],
  forgePrs: [],

  settings: DEFAULT_APP_SETTINGS,
  settingsOpen: false,
  settingsInitialTab: "appearance",
  settingsFocusProject: null,

  activeProjectRoot: null,
  worktreesByProject: {},
  stackBranchesByProject: {},
  prsByProject: {},
  prLoadingByProject: {},
  prErrorByProject: {},
  activeTabByProject: {},
  closedPrNumbersByProject: {},
  activePrDetail: null,
  activePrFileDiff: null,
  prDetailLoading: false,

  activeView: "live",
  graphScope: "local",
  inspectorVisible: true,
  zoomOrbit: "standard",
  expandedCapsuleIds: [],
  searchQuery: "",
  diffViewMode: "unified",
  zenDiff: false,

  selectedCommitOid: null,
  commitDetail: null,
  commitFileDiff: null,
  branchNetSummary: null,
  branchFileDiff: null,
  liveSummaryMode: "overall",

  selectedWorkingFile: null,
  activeWorkingDiff: null,
  activeImageDiff: null,

  dryRunPreview: null,
  ghostTargetOid: null,
  doctorReport: null,
  doctorOpen: false,
  timeMachineOpen: false,
  exposeOpen: false,
  commandPaletteOpen: false,
  cloneInitOpen: false,
  tapeExpanded: false,
  commandEvents: [],
  toast: null,
  loading: false,
  error: null,
  appVersion: "0.4.2",
  updateStatus: { state: "idle" },
  liveFollowEnabled: true,
  showOlderInLive: false,
  liveCheckoutsExpanded: true,
  liveActivityByProject: {},
  liveActivityByWorktree: {},
  liveActivityByFile: {},
  liveEvents: [],
  recentActivityTarget: null,

  setRepoInput: (repoInput) => set({ repoInput }),
  setWorkspacePath: (workspacePath) => set({ workspacePath }),
  setWorkspaceRepos: (workspaceRepos) => set({ workspaceRepos }),
  setReposByFolderId: (reposByFolderId) => {
    const folders = get().settings.workspaceFolders;
    const seen = new Set<string>();
    const flat: RepoSummary[] = [];
    for (const folder of folders) {
      for (const repo of reposByFolderId[folder.id] ?? []) {
        const key = normalizeProjectKey(repo.rootPath);
        if (!seen.has(key)) {
          seen.add(key);
          flat.push(repo);
        }
      }
    }
    set({ reposByFolderId, workspaceRepos: flat });
  },
  addWorkspaceFolder: (path, name, maxDepth = 3) => {
    const clean = path.trim();
    if (!clean) return;
    const norm = normalizeProjectKey(clean);
    const existing = get().settings.workspaceFolders;
    if (existing.some((f) => normalizeProjectKey(f.path) === norm)) {
      get().showToast("info", "Folder is already in your Spaces");
      return;
    }
    const segs = clean.replace(/[\\/]+$/, "").split(/[\\/]/).filter(Boolean);
    const derivedName = name?.trim() || segs[segs.length - 1] || "Space";
    const folder: WorkspaceFolder = {
      id: `space-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      name: derivedName,
      path: clean,
      maxDepth: Math.max(1, Math.min(6, maxDepth)),
      isCollapsed: false,
    };
    const nextFolders = [...existing, folder];
    get().updateSettings({
      workspaceFolders: nextFolders,
      workspacePath: nextFolders[0].path,
    });
  },
  removeWorkspaceFolder: (id) => {
    const nextFolders = get().settings.workspaceFolders.filter((f) => f.id !== id);
    const nextMap = { ...get().reposByFolderId };
    delete nextMap[id];
    get().updateSettings({
      workspaceFolders: nextFolders,
      workspacePath: nextFolders[0]?.path ?? get().settings.workspacePath,
    });
    get().setReposByFolderId(nextMap);
  },
  toggleWorkspaceFolderCollapsed: (id) => {
    const nextFolders = get().settings.workspaceFolders.map((f) =>
      f.id === id ? { ...f, isCollapsed: !f.isCollapsed } : f
    );
    get().updateSettings({ workspaceFolders: nextFolders });
  },
  updateWorkspaceFolder: (id, patch) => {
    const nextFolders = get().settings.workspaceFolders.map((f) =>
      f.id === id
        ? {
            ...f,
            ...(patch.name !== undefined && patch.name.trim()
              ? { name: patch.name.trim() }
              : {}),
            ...(patch.maxDepth !== undefined
              ? { maxDepth: Math.max(1, Math.min(6, patch.maxDepth)) }
              : {}),
          }
        : f
    );
    get().updateSettings({ workspaceFolders: nextFolders });
  },
  hydrateAppVersion: async () => {
    try {
      const version = await updaterAppVersion();
      if (version) set({ appVersion: version });
    } catch {
      // ignore outside Tauri
    }
  },
  setUpdateStatus: (updateStatus) => set({ updateStatus }),
  setLiveFollowEnabled: (liveFollowEnabled) => {
    set({ liveFollowEnabled });
    get().updateSettings({ liveFollowEnabled });
  },
  setShowOlderInLive: (showOlderInLive) => set({ showOlderInLive }),
  setLiveCheckoutsExpanded: (liveCheckoutsExpanded) => set({ liveCheckoutsExpanded }),
  markProjectLive: (projectRoot, timestampMs = Date.now()) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      liveActivityByProject: {
        ...state.liveActivityByProject,
        [key]: timestampMs,
      },
    }));
  },
  markWorktreeLive: (worktreePath, timestampMs = Date.now()) => {
    const key = normalizeProjectKey(worktreePath);
    set((state) => ({
      liveActivityByWorktree: {
        ...state.liveActivityByWorktree,
        [key]: timestampMs,
      },
    }));
  },
  markFileLive: (checkoutRoot, filePath, timestampMs = Date.now()) => {
    const key = `${normalizeProjectKey(checkoutRoot)}::${filePath}`;
    set((state) => ({
      liveActivityByFile: {
        ...state.liveActivityByFile,
        [key]: timestampMs,
      },
    }));
  },
  pushLiveEvent: (kind, worktreeLabel, worktreePath, isMain, summary, projectRoot, projectName) => {
    const ev: LiveActivityEvent = {
      id: `lev-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      timestampMs: Date.now(),
      kind,
      projectRoot,
      projectName,
      worktreeLabel,
      worktreePath,
      isMain,
      summary,
    };
    set((state) => ({
      liveEvents: [ev, ...state.liveEvents].slice(0, 60),
    }));
  },
  setRecentActivityTarget: (recentActivityTarget) => set({ recentActivityTarget }),
  checkForUpdates: async (manual = false) => {
    const current = get().updateStatus;
    if (current.state === "downloading" || current.state === "installing") return;
    const priorRelease =
      current.state === "available" || current.state === "failed"
        ? current.release
        : null;
    if (manual) {
      set({ updateStatus: { state: "checking" } });
    }
    try {
      const release = await updaterCheck(manual);
      if (release) {
        set({ updateStatus: { state: "available", release } });
        if (manual) {
          get().showToast("info", `Update v${release.version} available`);
        }
      } else {
        set({ updateStatus: { state: "upToDate", checkedAt: Date.now() } });
        if (manual) {
          get().showToast("success", `gCosmos is up to date (v${get().appVersion})`);
        }
      }
    } catch (err) {
      const message = String(err);
      if (manual || priorRelease === null) {
        set({
          updateStatus: { state: "failed", message, release: priorRelease },
        });
        if (manual) {
          get().showToast("error", `Update check failed: ${message}`);
        }
      }
    }
  },
  installAvailableUpdate: async () => {
    const current = get().updateStatus;
    const release =
      current.state === "available" || current.state === "failed"
        ? current.release
        : null;
    if (!release) return;
    set({ updateStatus: { state: "downloading", release } });
    try {
      await updaterInstallAndRestart(release);
      set({ updateStatus: { state: "installing", release } });
    } catch (err) {
      const message = String(err);
      set({
        updateStatus: { state: "failed", message, release },
      });
      get().showToast("error", `Auto-update failed: ${message}`);
    }
  },
  setActiveView: (activeView) => set({ activeView }),
  setGraphScope: (graphScope) => {
    set({ graphScope });
    get().updateSettings({ graphScope });
  },
  toggleInspectorVisible: () => {
    const next = !get().inspectorVisible;
    set({ inspectorVisible: next });
    get().updateSettings({ inspectorVisible: next });
  },
  setZoomOrbit: (zoomOrbit) => {
    set({ zoomOrbit, expandedCapsuleIds: [] });
    get().updateSettings({ zoomOrbit });
  },
  toggleCapsuleExpanded: (id) =>
    set((state) => ({
      expandedCapsuleIds: state.expandedCapsuleIds.includes(id)
        ? state.expandedCapsuleIds.filter((c) => c !== id)
        : [...state.expandedCapsuleIds, id],
    })),
  setSearchQuery: (searchQuery) => set({ searchQuery }),
  setDiffViewMode: (diffViewMode) => set({ diffViewMode }),
  toggleZenDiff: () => set((state) => ({ zenDiff: !state.zenDiff })),

  setObservatoryData: (
    summary,
    layout,
    macroCapsules,
    workingTree,
    stashes,
    lanes,
    snapshots,
    activeOperation,
    conflictedFiles,
    events
  ) =>
    set((state) => {
      const prevRoot = (state.summary?.rootPath ?? "").replace(/\\/g, "/").replace(/\/+$/, "").toLowerCase();
      const nextRoot = summary.rootPath.replace(/\\/g, "/").replace(/\/+$/, "").toLowerCase();
      const isDifferentRoot = prevRoot !== nextRoot;

      const keepCommit =
        !isDifferentRoot &&
        state.selectedCommitOid &&
        layout.rows.some((r) => r.commit.oid === state.selectedCommitOid)
          ? state.selectedCommitOid
          : summary.headOid &&
              layout.rows.some((r) => r.commit.oid === summary.headOid)
            ? summary.headOid
            : layout.rows[0]?.commit.oid ?? null;
      const commitChanged = isDifferentRoot || keepCommit !== state.selectedCommitOid;
      return {
        summary,
        layout,
        macroCapsules,
        workingTree,
        stashes,
        lanes,
        snapshots,
        activeOperation,
        conflictedFiles,
        selectedCommitOid: keepCommit,
        commitDetail: commitChanged ? null : state.commitDetail,
        commitFileDiff: commitChanged ? null : state.commitFileDiff,
        dryRunPreview: isDifferentRoot ? null : state.dryRunPreview,
        ghostTargetOid: isDifferentRoot ? null : state.ghostTargetOid,
        commandEvents: [...events, ...state.commandEvents].slice(0, 100),
      };
    }),

  setLanes: (lanes) => set({ lanes }),
  setSnapshots: (snapshots) => set({ snapshots }),
  setForgePrs: (forgePrs) => set({ forgePrs }),
  selectCommit: (selectedCommitOid) =>
    set({ selectedCommitOid, commitDetail: null, commitFileDiff: null }),
  setCommitDetail: (commitDetail, event) =>
    set((state) => ({
      commitDetail,
      commandEvents: event
        ? [event, ...state.commandEvents].slice(0, 100)
        : state.commandEvents,
    })),
  setCommitFileDiff: (commitFileDiff, event) =>
    set((state) => ({
      commitFileDiff,
      commandEvents: event
        ? [event, ...state.commandEvents].slice(0, 100)
        : state.commandEvents,
    })),
  setBranchNetSummary: (branchNetSummary) => set({ branchNetSummary }),
  setBranchFileDiff: (branchFileDiff, event) =>
    set((state) => ({
      branchFileDiff,
      commandEvents: event
        ? [event, ...state.commandEvents].slice(0, 100)
        : state.commandEvents,
    })),
  setLiveSummaryMode: (liveSummaryMode) => set({ liveSummaryMode }),

  selectWorkingFile: (selectedWorkingFile) => set({ selectedWorkingFile }),
  setActiveWorkingDiff: (activeWorkingDiff, event) =>
    set((state) => ({
      activeWorkingDiff,
      commandEvents: event
        ? [event, ...state.commandEvents].slice(0, 100)
        : state.commandEvents,
    })),
  setActiveImageDiff: (activeImageDiff) => set({ activeImageDiff }),

  setDryRunPreview: (dryRunPreview, event) =>
    set((state) => ({
      dryRunPreview,
      commandEvents: event
        ? [event, ...state.commandEvents].slice(0, 100)
        : state.commandEvents,
    })),
  setGhostTargetOid: (ghostTargetOid) => set({ ghostTargetOid }),
  setDoctorReport: (doctorReport) => set({ doctorReport }),
  setDoctorOpen: (doctorOpen) => set({ doctorOpen }),
  setTimeMachineOpen: (timeMachineOpen) => set({ timeMachineOpen }),
  setExposeOpen: (exposeOpen) => set({ exposeOpen }),
  setCommandPaletteOpen: (commandPaletteOpen) => set({ commandPaletteOpen }),
  setCloneInitOpen: (cloneInitOpen) => set({ cloneInitOpen }),
  toggleTape: () => set((state) => ({ tapeExpanded: !state.tapeExpanded })),
  appendCommandEvent: (event) =>
    set((state) => ({
      commandEvents: [event, ...state.commandEvents].slice(0, 100),
    })),
  showToast: (kind, message) =>
    set({ toast: { id: toastCounter++, kind, message } }),
  setLoading: (loading) => set({ loading }),
  setError: (error) => set({ error }),

  hydrateSettings: (settings) =>
    set({
      settings,
      workspacePath: settings.workspacePath || DEFAULT_APP_SETTINGS.workspacePath,
      diffViewMode: settings.defaultDiffMode || "unified",
      liveFollowEnabled: settings.liveFollowEnabled ?? true,
      graphScope: settings.graphScope ?? "local",
      zoomOrbit: settings.zoomOrbit ?? "standard",
      inspectorVisible: settings.inspectorVisible ?? true,
    }),

  updateSettings: (patch) => {
    const prev = get().settings;
    const next: AppSettings = {
      ...prev,
      ...patch,
      projectAppearances: patch.projectAppearances ?? prev.projectAppearances,
    };
    set((state) => ({
      settings: next,
      workspacePath:
        patch.workspacePath !== undefined ? patch.workspacePath : state.workspacePath,
      diffViewMode:
        patch.defaultDiffMode !== undefined ? patch.defaultDiffMode : state.diffViewMode,
    }));
    void saveAppSettings(next).catch(() => {});
    if (patch.backdropEffect !== undefined || patch.surfaceOpacity !== undefined) {
      void setWindowAppearance(1.0, next.backdropEffect).catch(() => {});
    }
  },

  setProjectAppearance: (projectPath, patch) => {
    const key = normalizeProjectKey(projectPath);
    if (!key) return;
    const prev = get().settings;
    const nextMap = { ...prev.projectAppearances };
    if (patch === null) {
      delete nextMap[key];
    } else {
      const merged: ProjectAppearanceOverride = {
        ...nextMap[key],
        ...patch,
      };
      if (
        !merged.themeId &&
        !merged.accentColor &&
        merged.surfaceOpacity == null &&
        !merged.ambientEffect &&
        merged.ambientEffectIntensity == null
      ) {
        delete nextMap[key];
      } else {
        nextMap[key] = merged;
      }
    }
    get().updateSettings({ projectAppearances: nextMap });
  },

  applyAmbientMode: (modeId, applyPreset = false) => {
    const spec = getAmbientModeSpec(modeId);
    if (!applyPreset) {
      get().updateSettings({ ambientEffect: spec.id });
      return;
    }
    if (spec.preset) {
      get().updateSettings({
        theme: spec.preset.themeId,
        accentColor: spec.preset.accentColor,
        ambientEffect: spec.id,
        ambientEffectIntensity: spec.preset.intensity,
        backdropEffect: spec.preset.backdropEffect,
        surfaceOpacity: spec.preset.surfaceOpacity,
        translucentChrome: spec.preset.translucentChrome,
      });
    } else {
      get().updateSettings({
        theme: DEFAULT_APP_SETTINGS.theme,
        accentColor: DEFAULT_APP_SETTINGS.accentColor,
        ambientEffect: "none",
        backdropEffect: DEFAULT_APP_SETTINGS.backdropEffect,
        surfaceOpacity: DEFAULT_APP_SETTINGS.surfaceOpacity,
        translucentChrome: DEFAULT_APP_SETTINGS.translucentChrome,
      });
    }
  },

  applyWinterPreset: (enabled) => {
    get().applyAmbientMode(enabled ? "snowfall" : "none", true);
  },

  setSettingsOpen: (settingsOpen, tab, focusProject) =>
    set((state) => ({
      settingsOpen,
      settingsInitialTab: tab ?? state.settingsInitialTab,
      settingsFocusProject:
        focusProject !== undefined ? focusProject : state.settingsFocusProject,
    })),

  toggleSidebarCollapsed: () => {
    const current = get().settings.sidebarCollapsed;
    get().updateSettings({ sidebarCollapsed: !current });
  },

  setActiveProjectRoot: (activeProjectRoot) => {
    set({ activeProjectRoot });
    if (activeProjectRoot && get().settings.lastProjectRoot !== activeProjectRoot) {
      get().updateSettings({ lastProjectRoot: activeProjectRoot });
    }
  },

  setProjectWorktrees: (projectRoot, worktrees) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      worktreesByProject: { ...state.worktreesByProject, [key]: worktrees },
    }));
  },

  setProjectStacks: (projectRoot, stacks) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      stackBranchesByProject: { ...state.stackBranchesByProject, [key]: stacks },
    }));
  },

  setProjectPrs: (projectRoot, prs) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      prsByProject: { ...state.prsByProject, [key]: prs },
      forgePrs:
        state.activeProjectRoot && normalizeProjectKey(state.activeProjectRoot) === key
          ? prs
          : state.forgePrs,
    }));
  },

  setProjectPrLoading: (projectRoot, loading) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      prLoadingByProject: { ...state.prLoadingByProject, [key]: loading },
    }));
  },

  setProjectPrError: (projectRoot, err) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      prErrorByProject: { ...state.prErrorByProject, [key]: err },
    }));
  },

  setActiveProjectTab: (projectRoot, tab) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      activeTabByProject: { ...state.activeTabByProject, [key]: tab },
    }));
  },

  closePrTab: (projectRoot, prNumber) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => {
      const existing = state.closedPrNumbersByProject[key] ?? [];
      const nextClosed = existing.includes(prNumber)
        ? existing
        : [...existing, prNumber];
      const currentTab = state.activeTabByProject[key];
      const nextTabs = { ...state.activeTabByProject };
      if (currentTab?.kind === "pr" && currentTab.number === prNumber) {
        nextTabs[key] = { kind: "main" };
      }
      return {
        closedPrNumbersByProject: {
          ...state.closedPrNumbersByProject,
          [key]: nextClosed,
        },
        activeTabByProject: nextTabs,
      };
    });
  },

  reopenAllPrTabs: (projectRoot) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      closedPrNumbersByProject: {
        ...state.closedPrNumbersByProject,
        [key]: [],
      },
    }));
  },

  setActivePrDetail: (activePrDetail) => set({ activePrDetail }),

  setActivePrFileDiff: (activePrFileDiff, event) =>
    set((state) => ({
      activePrFileDiff,
      commandEvents: event
        ? [event, ...state.commandEvents].slice(0, 100)
        : state.commandEvents,
    })),

  setPrDetailLoading: (prDetailLoading) => set({ prDetailLoading }),
}));
