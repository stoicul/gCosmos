export interface BranchRef {
  name: string;
  fullName: string;
  targetOid: string;
  isHead: boolean;
  isRemote: boolean;
}

export interface TagRef {
  name: string;
  targetOid: string;
}

export interface RepoSummary {
  rootPath: string;
  gitDir: string;
  repoName: string;
  headRef: string | null;
  headOid: string | null;
  isDetached: boolean;
  localBranches: BranchRef[];
  remoteBranches: BranchRef[];
  tags: TagRef[];
  remotes: string[];
  dirtyCount: number;
  untrackedCount: number;
  hasIndexLock: boolean;
}

export interface CommitNode {
  oid: string;
  shortOid: string;
  parents: string[];
  authorName: string;
  authorEmail: string;
  timestampEpoch: number;
  summary: string;
  refs: string[];
}

export interface GraphEdge {
  fromLane: number;
  toLane: number;
  toRow: number;
  colorIndex: number;
  isMerge: boolean;
}

export interface GraphRow {
  commit: CommitNode;
  lane: number;
  colorIndex: number;
  edges: GraphEdge[];
}

export interface GraphLayout {
  rows: GraphRow[];
  maxLanes: number;
}

export type FileStatusKind =
  | "modified"
  | "added"
  | "deleted"
  | "renamed"
  | "untracked"
  | "conflicted";

export interface WorkingTreeFile {
  path: string;
  status: FileStatusKind;
  staged: boolean;
}

export type DryRunOutcome =
  | { kind: "cleanMerge"; treeOid: string }
  | { kind: "conflicts"; conflictedPaths: string[]; messages: string[] }
  | { kind: "unsupported"; reason: string }
  | { kind: "error"; message: string };

export interface DryRunPreview {
  baseRef: string;
  headRef: string;
  outcome: DryRunOutcome;
  durationMs: number;
}

export interface GitCommandEvent {
  id: string;
  program: string;
  argsRedacted: string[];
  cwd: string;
  durationMs: number;
  exitCode: number;
  stdoutPreview: string;
  stderrPreview: string;
  timestampUtc: string;
}

export type CheckSeverity = "ok" | "warn" | "error" | "info";

export interface DoctorCheck {
  id: string;
  title: string;
  severity: CheckSeverity;
  summary: string;
  detail: string;
  suggestion: string | null;
}

export interface ForgeCliStatus {
  name: string;
  installed: boolean;
  version: string | null;
  authenticated: boolean;
  accountHint: string | null;
}

export interface DoctorReport {
  gitPath: string | null;
  gitVersion: string | null;
  supportsMergeTree: boolean;
  supportsUpdateRefs: boolean;
  forgeClis: ForgeCliStatus[];
  checks: DoctorCheck[];
}

export interface RepoObservatoryPayload {
  summary: RepoSummary;
  layout: GraphLayout;
  workingTree: WorkingTreeFile[];
  commandEvents: GitCommandEvent[];
}

export interface DryRunResponse {
  preview: DryRunPreview;
  commandEvent: GitCommandEvent;
}
