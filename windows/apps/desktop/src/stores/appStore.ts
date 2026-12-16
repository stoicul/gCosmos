import { create } from "zustand";
import type {
  DoctorReport,
  DryRunPreview,
  GitCommandEvent,
  GraphLayout,
  RepoSummary,
  WorkingTreeFile,
} from "../bridge/types";

interface AppState {
  workspacePath: string;
  repoInput: string;
  workspaceRepos: RepoSummary[];
  summary: RepoSummary | null;
  layout: GraphLayout | null;
  workingTree: WorkingTreeFile[];
  selectedCommitOid: string | null;
  dryRunPreview: DryRunPreview | null;
  doctorReport: DoctorReport | null;
  doctorOpen: boolean;
  tapeExpanded: boolean;
  commandEvents: GitCommandEvent[];
  loading: boolean;
  error: string | null;

  setRepoInput: (path: string) => void;
  setWorkspacePath: (path: string) => void;
  setWorkspaceRepos: (repos: RepoSummary[]) => void;
  setObservatoryData: (
    summary: RepoSummary,
    layout: GraphLayout,
    workingTree: WorkingTreeFile[],
    events: GitCommandEvent[]
  ) => void;
  selectCommit: (oid: string | null) => void;
  setDryRunPreview: (preview: DryRunPreview | null, event?: GitCommandEvent) => void;
  setDoctorReport: (report: DoctorReport) => void;
  setDoctorOpen: (open: boolean) => void;
  toggleTape: () => void;
  appendCommandEvent: (event: GitCommandEvent) => void;
  setLoading: (loading: boolean) => void;
  setError: (error: string | null) => void;
}

export const useAppStore = create<AppState>((set) => ({
  workspacePath: "D:\\development",
  repoInput: "D:\\development\\tCosmos",
  workspaceRepos: [],
  summary: null,
  layout: null,
  workingTree: [],
  selectedCommitOid: null,
  dryRunPreview: null,
  doctorReport: null,
  doctorOpen: false,
  tapeExpanded: false,
  commandEvents: [],
  loading: false,
  error: null,

  setRepoInput: (repoInput) => set({ repoInput }),
  setWorkspacePath: (workspacePath) => set({ workspacePath }),
  setWorkspaceRepos: (workspaceRepos) => set({ workspaceRepos }),
  setObservatoryData: (summary, layout, workingTree, events) =>
    set((state) => ({
      summary,
      layout,
      workingTree,
      selectedCommitOid: layout.rows[0]?.commit.oid ?? null,
      dryRunPreview: null,
      error: null,
      commandEvents: [...events, ...state.commandEvents].slice(0, 100),
    })),
  selectCommit: (selectedCommitOid) => set({ selectedCommitOid }),
  setDryRunPreview: (dryRunPreview, event) =>
    set((state) => ({
      dryRunPreview,
      commandEvents: event
        ? [event, ...state.commandEvents].slice(0, 100)
        : state.commandEvents,
    })),
  setDoctorReport: (doctorReport) => set({ doctorReport }),
  setDoctorOpen: (doctorOpen) => set({ doctorOpen }),
  toggleTape: () => set((state) => ({ tapeExpanded: !state.tapeExpanded })),
  appendCommandEvent: (event) =>
    set((state) => ({
      commandEvents: [event, ...state.commandEvents].slice(0, 100),
    })),
  setLoading: (loading) => set({ loading }),
  setError: (error) => set({ error }),
}));
