import { create } from "zustand";
import { saveAppSettings, setWindowAppearance } from "../bridge/gcosmosBridge";
import type {
  ActiveOperation,
  AmbientEffect,
  AppSettings,
  CommitDetail,
  DoctorReport,
  DryRunPreview,
  FileDiff,
  ForgePullRequest,
  GitCommandEvent,
  GraphLayout,
  ImageDiffData,
  MacroCapsule,
  PrDetail,
  ProjectAppearanceOverride,
  ProjectTabRef,
  RepoSummary,
  SnapshotEntry,
  StagingLane,
  StashEntry,
  WorkingTreeFile,
  WorktreeInfo,
  ZoomOrbit,
} from "../bridge/types";
import { getAmbientModeSpec, normalizeProjectKey } from "../features/settings/themes";

export type ActiveView =
  | "constellation"
  | "staging"
  | "conflicts"
  | "rebase"
  | "orbit"
  | "explore";
export type DiffViewMode = "unified" | "split";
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
  commitLimit: 300,
  autoLoadPrsAndWorktrees: true,
  autoFetchMinutes: 0,
  defaultPullRebase: false,
  defaultDiffMode: "unified",
  preferredTerminal: "tcosmos",
  sidebarCollapsed: false,
  projectAppearances: {},
};

interface AppState {
  workspacePath: string;
  repoInput: string;
  workspaceRepos: RepoSummary[];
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
  prsByProject: Record<string, ForgePullRequest[]>;
  prLoadingByProject: Record<string, boolean>;
  prErrorByProject: Record<string, string | null>;
  activeTabByProject: Record<string, ProjectTabRef>;
  closedPrNumbersByProject: Record<string, number[]>;
  activePrDetail: PrDetail | null;
  activePrFileDiff: FileDiff | null;
  prDetailLoading: boolean;

  activeView: ActiveView;
  zoomOrbit: ZoomOrbit;
  expandedCapsuleIds: string[];
  searchQuery: string;
  diffViewMode: DiffViewMode;
  zenDiff: boolean;

  selectedCommitOid: string | null;
  commitDetail: CommitDetail | null;
  commitFileDiff: FileDiff | null;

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

  setRepoInput: (path: string) => void;
  setWorkspacePath: (path: string) => void;
  setWorkspaceRepos: (repos: RepoSummary[]) => void;
  setActiveView: (view: ActiveView) => void;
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
  prsByProject: {},
  prLoadingByProject: {},
  prErrorByProject: {},
  activeTabByProject: {},
  closedPrNumbersByProject: {},
  activePrDetail: null,
  activePrFileDiff: null,
  prDetailLoading: false,

  activeView: "constellation",
  zoomOrbit: "standard",
  expandedCapsuleIds: [],
  searchQuery: "",
  diffViewMode: "unified",
  zenDiff: false,

  selectedCommitOid: null,
  commitDetail: null,
  commitFileDiff: null,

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

  setRepoInput: (repoInput) => set({ repoInput }),
  setWorkspacePath: (workspacePath) => set({ workspacePath }),
  setWorkspaceRepos: (workspaceRepos) => set({ workspaceRepos }),
  setActiveView: (activeView) => set({ activeView }),
  setZoomOrbit: (zoomOrbit) => set({ zoomOrbit, expandedCapsuleIds: [] }),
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
      const keepCommit =
        state.selectedCommitOid &&
        layout.rows.some((r) => r.commit.oid === state.selectedCommitOid)
          ? state.selectedCommitOid
          : layout.rows[0]?.commit.oid ?? null;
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
        dryRunPreview: null,
        ghostTargetOid: null,
        error: null,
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

  setActiveProjectRoot: (activeProjectRoot) => set({ activeProjectRoot }),

  setProjectWorktrees: (projectRoot, worktrees) => {
    const key = normalizeProjectKey(projectRoot);
    set((state) => ({
      worktreesByProject: { ...state.worktreesByProject, [key]: worktrees },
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
