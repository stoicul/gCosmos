export interface BranchRef {
  name: string;
  fullName: string;
  targetOid: string;
  isHead: boolean;
  isRemote: boolean;
  lastCommitEpoch?: number;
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
  lastActivityEpoch?: number;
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

export type DiffLineKind = "context" | "added" | "removed";

export interface WordSpan {
  start: number;
  end: number;
  emphasized: boolean;
}

export interface DiffLine {
  kind: DiffLineKind;
  oldLineNo: number | null;
  newLineNo: number | null;
  content: string;
  spans: WordSpan[];
  /** True when this line is the last one and has no line break after it. */
  noNewline?: boolean;
}

export interface DiffHunk {
  index: number;
  header: string;
  oldStart: number;
  oldLines: number;
  newStart: number;
  newLines: number;
  lines: DiffLine[];
}

export interface FileDiff {
  path: string;
  oldPath: string | null;
  isBinary: boolean;
  staged: boolean;
  additions: number;
  deletions: number;
  hunks: DiffHunk[];
  rawPatch: string;
}

export interface CommitChangedFile {
  path: string;
  status: string;
  additions: number;
  deletions: number;
}

export interface CommitDetail {
  commit: CommitNode;
  body: string;
  files: CommitChangedFile[];
}

export interface BranchNetSummary {
  baseRef: string;
  baseOid: string;
  headOid: string;
  commitCount: number;
  files: CommitChangedFile[];
  totalAdditions: number;
  totalDeletions: number;
}

export interface StashEntry {
  index: number;
  reference: string;
  message: string;
  oid: string;
}

export interface MutationResult {
  ok: boolean;
  summary: string;
  commandEvent: GitCommandEvent;
}

export type ZoomOrbit = "macro" | "standard" | "micro";
export type GraphScope = "current" | "local" | "all";

export type LiveEventKind =
  | "worktreeCreated"
  | "filesChanged"
  | "commitLanded"
  | "branchSwitched"
  | "prUpdated";

export interface LiveActivityEvent {
  id: string;
  timestampMs: number;
  kind: LiveEventKind;
  projectRoot?: string;
  projectName?: string;
  worktreeLabel: string;
  worktreePath: string;
  isMain: boolean;
  summary: string;
}

export interface MacroCapsule {
  id: string;
  count: number;
  headOid: string;
  tailOid: string;
  startRow: number;
  endRow: number;
  authors: string[];
  summaryHint: string;
}

export type StagingLaneKind = "bucket" | "quarantine";

export interface StagingLane {
  id: string;
  name: string;
  kind: StagingLaneKind;
  color: string;
  draftSummary: string;
  draftBody: string;
  files: string[];
}

export interface SnapshotEntry {
  id: string;
  timestampUtc: string;
  actionLabel: string;
  headRef: string | null;
  headOid: string | null;
  worktreeTreeOid: string | null;
  snapshotRef: string | null;
  dirtyCount: number;
}

// Phase 4
export type ActiveOperation = "none" | "merge" | "rebase" | "cherryPick" | "revert";

export interface ConflictBlameHint {
  shortOid: string;
  author: string;
  relativeTime: string;
  summary: string;
}

export type ConflictSegment =
  | { kind: "clean"; text: string }
  | {
      kind: "conflict";
      id: string;
      startLine: number;
      oursLabel: string;
      theirsLabel: string;
      oursLines: string;
      baseLines: string | null;
      theirsLines: string;
      oursEmpty: boolean;
      theirsEmpty: boolean;
      trivialSuggestion: string | null;
    };

export interface ConflictFileDetail {
  path: string;
  segments: ConflictSegment[];
  conflictCount: number;
  /** False for binary, deleted or otherwise unmarked files: only a whole side can be kept. */
  textResolvable: boolean;
  oursExists: boolean;
  theirsExists: boolean;
  oursBlame: ConflictBlameHint | null;
  theirsBlame: ConflictBlameHint | null;
}

export interface ConflictDetailResponse {
  detail: ConflictFileDetail;
  commandEvent: GitCommandEvent;
}

export type RebaseAction = "pick" | "reword" | "squash" | "fixup" | "drop";

export interface RebasePlanItem {
  oid: string;
  shortOid: string;
  authorName: string;
  summary: string;
  action: RebaseAction;
  newMessage: string | null;
}

export interface AbsorbSuggestion {
  filePath: string;
  hunkIndex: number;
  hunkHeader: string;
  targetOid: string;
  targetShortOid: string;
  targetSummary: string;
}

// Phase 5
export interface WorktreeInfo {
  path: string;
  headOid: string;
  branch: string | null;
  isMain: boolean;
  isDetached: boolean;
  isPrunable: boolean;
  dirtyCount?: number;
  lastActivityEpoch?: number;
}

export interface StackBranchNode {
  name: string;
  parentBranch: string | null;
  /** True when the parent was set by the user instead of assumed. */
  parentLinked: boolean;
  aheadOfParent: number;
  isHead: boolean;
}

export interface SubmoduleInfo {
  path: string;
  oid: string;
  status: string;
  describe: string;
}

export interface LfsStatusInfo {
  installed: boolean;
  version: string | null;
  trackedPatterns: string[];
  trackedFilesCount: number;
}

export interface ImageDiffData {
  path: string;
  mimeType: string;
  oldDataUrl: string | null;
  newDataUrl: string | null;
}

// Phase 6
export interface BisectState {
  active: boolean;
  currentOid: string | null;
  logLines: string[];
}

export interface FileHistoryEntry {
  oid: string;
  shortOid: string;
  author: string;
  timestampEpoch: number;
  summary: string;
}

export interface BlameLine {
  lineNo: number;
  shortOid: string;
  author: string;
  timestampEpoch: number;
  summary: string;
  content: string;
}

export interface PickaxeHit {
  oid: string;
  shortOid: string;
  author: string;
  timestampEpoch: number;
  summary: string;
}

export interface IgnoreRuleMatch {
  path: string;
  ignored: boolean;
  sourceFile: string | null;
  lineNo: number | null;
  pattern: string | null;
}

export interface BloatObject {
  oid: string;
  sizeBytes: number;
  path: string;
}

export interface ForgePullRequest {
  number: number;
  title: string;
  state: string;
  headRef: string;
  author: string;
  url: string;
  checksState: string;
  baseRef?: string;
  isDraft?: boolean;
  additions?: number;
  deletions?: number;
  changedFiles?: number;
  reviewDecision?: string;
  updatedAt?: string;
  body?: string;
}

export interface PrCheckItem {
  name: string;
  status: string;
  conclusion: string;
}

export interface PrDetail {
  pr: ForgePullRequest;
  checks: PrCheckItem[];
  files: CommitChangedFile[];
}

export type BackdropEffect = "none" | "acrylic" | "mica" | "tabbed";
export type AmbientEffect = "none" | "snowfall";

export interface GitConfigSettings {
  scope: string;
  userName: string | null;
  userEmail: string | null;
  defaultBranch: string | null;
  pullRebase: string | null;
  fetchPrune: string | null;
  coreAutocrlf: string | null;
  commitGpgsign: string | null;
  pushAutoSetupRemote: string | null;
}

export interface ProjectAppearanceOverride {
  themeId?: string | null;
  accentColor?: string | null;
  surfaceOpacity?: number | null;
  ambientEffect?: AmbientEffect | null;
  ambientEffectIntensity?: number | null;
}

export interface WorkspaceFolder {
  id: string;
  name: string;
  path: string;
  maxDepth: number;
  isCollapsed: boolean;
}

export interface AvailableRelease {
  version: string;
  tagName: string;
  releaseNotes: string;
  htmlUrl: string;
  assetName: string;
  downloadUrl: string;
  assetSize: number;
}

export interface UpdateProgressEvent {
  stage: "downloading" | "installing" | string;
  version: string;
  message?: string | null;
}

export type UpdateStatus =
  | { state: "idle" }
  | { state: "checking" }
  | { state: "upToDate"; checkedAt: number }
  | { state: "available"; release: AvailableRelease }
  | { state: "downloading"; release: AvailableRelease }
  | { state: "installing"; release: AvailableRelease }
  | { state: "failed"; message: string; release: AvailableRelease | null };

export interface AppSettings {
  theme: string;
  accentColor: string | null;
  surfaceOpacity: number;
  backdropEffect: BackdropEffect;
  translucentChrome: boolean;
  ambientEffect: AmbientEffect;
  ambientEffectIntensity: number;
  monoFontSize: number;
  workspacePath: string;
  workspaceFolders: WorkspaceFolder[];
  commitLimit: number;
  autoLoadPrsAndWorktrees: boolean;
  autoFetchMinutes: number;
  defaultPullRebase: boolean;
  defaultDiffMode: "unified" | "split";
  preferredTerminal: "tcosmos" | "terminal" | "powershell";
  sidebarCollapsed: boolean;
  liveFollowEnabled?: boolean;
  graphScope?: GraphScope;
  zoomOrbit?: ZoomOrbit;
  inspectorVisible?: boolean;
  lastProjectRoot?: string | null;
  projectAppearances: Record<string, ProjectAppearanceOverride>;
}

export type ProjectTabRef =
  | { kind: "main" }
  | { kind: "worktree"; path: string }
  | { kind: "pr"; number: number };

export interface BatchFetchEntry {
  repoPath: string;
  ok: boolean;
  message: string;
}

export interface RepoObservatoryPayload {
  summary: RepoSummary;
  layout: GraphLayout;
  macroCapsules: MacroCapsule[];
  workingTree: WorkingTreeFile[];
  stashes: StashEntry[];
  lanes: StagingLane[];
  snapshots: SnapshotEntry[];
  activeOperation: ActiveOperation;
  conflictedFiles: string[];
  commandEvents: GitCommandEvent[];
}

export interface DryRunResponse {
  preview: DryRunPreview;
  commandEvent: GitCommandEvent;
}

export interface FileDiffResponse {
  diff: FileDiff;
  commandEvent: GitCommandEvent;
}

export interface CommitDetailResponse {
  detail: CommitDetail;
  commandEvent: GitCommandEvent;
}
