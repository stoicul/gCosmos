import { invoke } from "@tauri-apps/api/core";
import type {
  AbsorbSuggestion,
  AppSettings,
  AvailableRelease,
  BackdropEffect,
  BatchFetchEntry,
  BisectState,
  BlameLine,
  BloatObject,
  BranchNetSummary,
  CommitDetailResponse,
  ConflictDetailResponse,
  DoctorReport,
  DryRunResponse,
  FileDiffResponse,
  FileHistoryEntry,
  ForgePullRequest,
  GitConfigSettings,
  GraphScope,
  IgnoreRuleMatch,
  ImageDiffData,
  LfsStatusInfo,
  MutationResult,
  PickaxeHit,
  PrDetail,
  RebasePlanItem,
  RepoObservatoryPayload,
  RepoSummary,
  SnapshotEntry,
  StackBranchNode,
  StagingLane,
  SubmoduleInfo,
  WorkspaceFolder,
  WorktreeInfo,
} from "./types";

export function isTauriRuntime(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

const LOCAL_SETTINGS_KEY = "gcosmos_settings_v1";

export async function runGitDoctor(repoPath?: string): Promise<DoctorReport> {
  return invoke<DoctorReport>("run_git_doctor", {
    repoPath: repoPath ?? null,
  });
}

export async function openRepoObservatory(
  repoPath: string,
  commitLimit = 300,
  scope: GraphScope = "local"
): Promise<RepoObservatoryPayload> {
  return invoke<RepoObservatoryPayload>("open_repo_observatory", {
    repoPath,
    commitLimit,
    scope,
  });
}

export async function dryRunMerge(
  repoPath: string,
  baseRef: string,
  headRef: string
): Promise<DryRunResponse> {
  return invoke<DryRunResponse>("dry_run_merge", {
    repoPath,
    baseRef,
    headRef,
  });
}

export async function scanWorkspaceRepos(
  rootPath: string,
  maxDepth = 3
): Promise<RepoSummary[]> {
  return invoke<RepoSummary[]>("scan_workspace_repos", { rootPath, maxDepth });
}

export async function scanWorkspaceFolders(
  folders: WorkspaceFolder[]
): Promise<Record<string, RepoSummary[]>> {
  return invoke<Record<string, RepoSummary[]>>("scan_workspace_folders", { folders });
}

export async function pickFolderDialog(
  initialPath?: string | null
): Promise<string | null> {
  if (!isTauriRuntime()) return null;
  return invoke<string | null>("pick_folder_dialog", {
    initialPath: initialPath ?? null,
  });
}

export async function getWorkingFileDiff(
  repoPath: string,
  filePath: string,
  staged: boolean,
  isUntracked: boolean
): Promise<FileDiffResponse> {
  return invoke<FileDiffResponse>("get_working_file_diff", {
    repoPath,
    filePath,
    staged,
    isUntracked,
  });
}

export async function getCommitDetail(
  repoPath: string,
  oid: string
): Promise<CommitDetailResponse> {
  return invoke<CommitDetailResponse>("get_commit_detail", { repoPath, oid });
}

export async function getCommitFileDiff(
  repoPath: string,
  oid: string,
  filePath: string,
  fullContext = false
): Promise<FileDiffResponse> {
  return invoke<FileDiffResponse>("get_commit_file_diff", {
    repoPath,
    oid,
    filePath,
    fullContext,
  });
}

export async function getBranchNetSummary(
  repoPath: string
): Promise<BranchNetSummary | null> {
  return invoke<BranchNetSummary | null>("get_branch_net_summary", { repoPath });
}

export async function getRangeFileDiff(
  repoPath: string,
  baseOid: string,
  headOid: string,
  filePath: string
): Promise<FileDiffResponse> {
  return invoke<FileDiffResponse>("get_range_file_diff", {
    repoPath,
    baseOid,
    headOid,
    filePath,
  });
}

export async function stageFiles(
  repoPath: string,
  paths: string[]
): Promise<MutationResult> {
  return invoke<MutationResult>("stage_files_cmd", { repoPath, paths });
}

export async function unstageFiles(
  repoPath: string,
  paths: string[]
): Promise<MutationResult> {
  return invoke<MutationResult>("unstage_files_cmd", { repoPath, paths });
}

export async function stageAll(repoPath: string): Promise<MutationResult> {
  return invoke<MutationResult>("stage_all_cmd", { repoPath });
}

export async function stageAllSafe(repoPath: string): Promise<MutationResult> {
  return invoke<MutationResult>("stage_all_safe_cmd", { repoPath });
}

export async function unstageAll(repoPath: string): Promise<MutationResult> {
  return invoke<MutationResult>("unstage_all_cmd", { repoPath });
}

export async function discardFile(
  repoPath: string,
  filePath: string,
  isUntracked: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("discard_file_cmd", {
    repoPath,
    filePath,
    isUntracked,
  });
}

export async function stageHunk(
  repoPath: string,
  filePath: string,
  staged: boolean,
  hunkIndex: number,
  reverse: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("stage_hunk_cmd", {
    repoPath,
    filePath,
    staged,
    hunkIndex,
    reverse,
  });
}

export async function stageLines(
  repoPath: string,
  filePath: string,
  staged: boolean,
  hunkIndex: number,
  selectedIndices: number[],
  reverse: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("stage_lines_cmd", {
    repoPath,
    filePath,
    staged,
    hunkIndex,
    selectedIndices,
    reverse,
  });
}

export async function commitChanges(
  repoPath: string,
  summary: string,
  body: string | null,
  amend: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("commit_changes_cmd", {
    repoPath,
    summary,
    body,
    amend,
  });
}

export async function checkoutBranch(
  repoPath: string,
  branchName: string
): Promise<MutationResult> {
  return invoke<MutationResult>("checkout_branch_cmd", { repoPath, branchName });
}

export async function createBranch(
  repoPath: string,
  name: string,
  startPoint: string | null,
  checkout: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("create_branch_cmd", {
    repoPath,
    name,
    startPoint,
    checkout,
  });
}

export async function deleteBranch(
  repoPath: string,
  name: string,
  force: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("delete_branch_cmd", { repoPath, name, force });
}

export async function mergeBranch(
  repoPath: string,
  sourceRef: string
): Promise<MutationResult> {
  return invoke<MutationResult>("merge_branch_cmd", { repoPath, sourceRef });
}

export async function cherryPickCommit(
  repoPath: string,
  oid: string
): Promise<MutationResult> {
  return invoke<MutationResult>("cherry_pick_cmd", { repoPath, oid });
}

export async function revertCommit(
  repoPath: string,
  oid: string
): Promise<MutationResult> {
  return invoke<MutationResult>("revert_commit_cmd", { repoPath, oid });
}

export async function createTag(
  repoPath: string,
  name: string,
  targetOid: string | null,
  message: string | null
): Promise<MutationResult> {
  return invoke<MutationResult>("create_tag_cmd", {
    repoPath,
    name,
    targetOid,
    message,
  });
}

export async function deleteTag(
  repoPath: string,
  name: string
): Promise<MutationResult> {
  return invoke<MutationResult>("delete_tag_cmd", { repoPath, name });
}

export async function fetchRemote(
  repoPath: string,
  remote: string | null
): Promise<MutationResult> {
  return invoke<MutationResult>("fetch_cmd", { repoPath, remote });
}

export async function pullCurrent(
  repoPath: string,
  rebase: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("pull_cmd", { repoPath, rebase });
}

export async function pushCurrent(
  repoPath: string,
  forceWithLease: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("push_cmd", { repoPath, forceWithLease });
}

export async function createStash(
  repoPath: string,
  message: string | null,
  includeUntracked: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("create_stash_cmd", {
    repoPath,
    message,
    includeUntracked,
  });
}

export async function applyStash(
  repoPath: string,
  stashRef: string,
  pop: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("apply_stash_cmd", {
    repoPath,
    stashRef,
    pop,
  });
}

export async function dropStash(
  repoPath: string,
  stashRef: string
): Promise<MutationResult> {
  return invoke<MutationResult>("drop_stash_cmd", { repoPath, stashRef });
}

export async function cloneRepo(
  url: string,
  destination: string
): Promise<MutationResult> {
  return invoke<MutationResult>("clone_repo_cmd", { url, destination });
}

export async function initRepo(path: string): Promise<MutationResult> {
  return invoke<MutationResult>("init_repo_cmd", { path });
}

export async function captureSnapshot(
  repoPath: string,
  label: string
): Promise<SnapshotEntry> {
  return invoke<SnapshotEntry>("capture_snapshot_cmd", { repoPath, label });
}

export async function restoreSnapshot(
  repoPath: string,
  snapshotId: string
): Promise<MutationResult> {
  return invoke<MutationResult>("restore_snapshot_cmd", {
    repoPath,
    snapshotId,
  });
}

export async function upsertStagingLane(
  repoPath: string,
  lane: StagingLane
): Promise<StagingLane[]> {
  return invoke<StagingLane[]>("upsert_staging_lane_cmd", { repoPath, lane });
}

export async function deleteStagingLane(
  repoPath: string,
  laneId: string
): Promise<StagingLane[]> {
  return invoke<StagingLane[]>("delete_staging_lane_cmd", {
    repoPath,
    laneId,
  });
}

export async function assignFileToLane(
  repoPath: string,
  laneId: string | null,
  filePath: string
): Promise<StagingLane[]> {
  return invoke<StagingLane[]>("assign_file_to_lane_cmd", {
    repoPath,
    laneId,
    filePath,
  });
}

export async function commitLane(
  repoPath: string,
  laneId: string,
  summary: string,
  body: string | null
): Promise<MutationResult> {
  return invoke<MutationResult>("commit_lane_cmd", {
    repoPath,
    laneId,
    summary,
    body,
  });
}

// Phase 4
export async function getConflictFile(
  repoPath: string,
  filePath: string
): Promise<ConflictDetailResponse> {
  return invoke<ConflictDetailResponse>("get_conflict_file_cmd", {
    repoPath,
    filePath,
  });
}

export async function resolveConflictSide(
  repoPath: string,
  filePath: string,
  useTheirs: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("resolve_conflict_side_cmd", { repoPath, filePath, useTheirs });
}

export async function resolveConflictFile(
  repoPath: string,
  filePath: string,
  resolvedContent: string
): Promise<MutationResult> {
  return invoke<MutationResult>("resolve_conflict_file_cmd", {
    repoPath,
    filePath,
    resolvedContent,
  });
}

export async function continueActiveOperation(
  repoPath: string
): Promise<MutationResult> {
  return invoke<MutationResult>("continue_operation_cmd", { repoPath });
}

export async function abortActiveOperation(
  repoPath: string
): Promise<MutationResult> {
  return invoke<MutationResult>("abort_operation_cmd", { repoPath });
}

export async function getRebasePlan(
  repoPath: string,
  ontoRef: string
): Promise<RebasePlanItem[]> {
  return invoke<RebasePlanItem[]>("get_rebase_plan_cmd", {
    repoPath,
    ontoRef,
  });
}

export async function executeRebasePlan(
  repoPath: string,
  ontoRef: string,
  items: RebasePlanItem[]
): Promise<MutationResult> {
  return invoke<MutationResult>("execute_rebase_plan_cmd", {
    repoPath,
    ontoRef,
    items,
  });
}

export async function analyzeSmartAbsorb(
  repoPath: string,
  baseRef: string
): Promise<AbsorbSuggestion[]> {
  return invoke<AbsorbSuggestion[]>("analyze_absorb_cmd", {
    repoPath,
    baseRef,
  });
}

export async function applySmartAbsorb(
  repoPath: string,
  suggestions: AbsorbSuggestion[]
): Promise<MutationResult> {
  return invoke<MutationResult>("apply_absorb_cmd", {
    repoPath,
    suggestions,
  });
}

// Phase 5
export async function listWorktrees(repoPath: string): Promise<WorktreeInfo[]> {
  return invoke<WorktreeInfo[]>("list_worktrees_cmd", { repoPath });
}

export async function addWorktree(
  repoPath: string,
  worktreePath: string,
  branch: string,
  createNew: boolean,
  startPoint: string | null
): Promise<MutationResult> {
  return invoke<MutationResult>("add_worktree_cmd", {
    repoPath,
    worktreePath,
    branch,
    createNew,
    startPoint,
  });
}

export async function removeWorktree(
  repoPath: string,
  worktreePath: string,
  force: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("remove_worktree_cmd", {
    repoPath,
    worktreePath,
    force,
  });
}

export async function pruneWorktrees(repoPath: string): Promise<MutationResult> {
  return invoke<MutationResult>("prune_worktrees_cmd", { repoPath });
}

export async function getBranchStacks(
  repoPath: string
): Promise<StackBranchNode[]> {
  return invoke<StackBranchNode[]>("get_branch_stacks_cmd", { repoPath });
}

export async function setStackParent(
  repoPath: string,
  branch: string,
  parentBranch: string | null
): Promise<MutationResult> {
  return invoke<MutationResult>("set_stack_parent_cmd", {
    repoPath,
    branch,
    parentBranch,
  });
}

export async function restackCascade(
  repoPath: string,
  rootBranch: string
): Promise<MutationResult> {
  return invoke<MutationResult>("restack_cascade_cmd", {
    repoPath,
    rootBranch,
  });
}

export async function listSubmodules(repoPath: string): Promise<SubmoduleInfo[]> {
  return invoke<SubmoduleInfo[]>("list_submodules_cmd", { repoPath });
}

export async function updateSubmodules(
  repoPath: string,
  init: boolean,
  recursive: boolean
): Promise<MutationResult> {
  return invoke<MutationResult>("update_submodules_cmd", {
    repoPath,
    init,
    recursive,
  });
}

export async function inspectLfs(repoPath: string): Promise<LfsStatusInfo> {
  return invoke<LfsStatusInfo>("inspect_lfs_cmd", { repoPath });
}

export async function lfsPull(repoPath: string): Promise<MutationResult> {
  return invoke<MutationResult>("lfs_pull_cmd", { repoPath });
}

export async function getImageDiff(
  repoPath: string,
  filePath: string,
  staged: boolean
): Promise<ImageDiffData> {
  return invoke<ImageDiffData>("get_image_diff_cmd", {
    repoPath,
    filePath,
    staged,
  });
}

export async function openExternalApp(
  path: string,
  mode: "explorer" | "tcosmos" | "terminal" | "powershell" | "url"
): Promise<string> {
  return invoke<string>("open_external_cmd", { path, mode });
}

// Phase 6
export async function getBisectState(repoPath: string): Promise<BisectState> {
  return invoke<BisectState>("get_bisect_state_cmd", { repoPath });
}

export async function bisectStart(
  repoPath: string,
  badRef: string,
  goodRef: string
): Promise<MutationResult> {
  return invoke<MutationResult>("bisect_start_cmd", {
    repoPath,
    badRef,
    goodRef,
  });
}

export async function bisectMark(
  repoPath: string,
  verdict: "good" | "bad" | "skip"
): Promise<MutationResult> {
  return invoke<MutationResult>("bisect_mark_cmd", { repoPath, verdict });
}

export async function bisectReset(repoPath: string): Promise<MutationResult> {
  return invoke<MutationResult>("bisect_reset_cmd", { repoPath });
}

export async function getFileHistory(
  repoPath: string,
  filePath: string,
  limit = 50
): Promise<FileHistoryEntry[]> {
  return invoke<FileHistoryEntry[]>("file_history_cmd", {
    repoPath,
    filePath,
    limit,
  });
}

export async function readFileAtCommit(
  repoPath: string,
  oid: string,
  filePath: string
): Promise<string> {
  return invoke<string>("read_file_at_commit_cmd", {
    repoPath,
    oid,
    filePath,
  });
}

export async function blameFile(
  repoPath: string,
  filePath: string
): Promise<BlameLine[]> {
  return invoke<BlameLine[]>("blame_file_cmd", { repoPath, filePath });
}

export async function pickaxeSearch(
  repoPath: string,
  query: string,
  isRegex: boolean
): Promise<PickaxeHit[]> {
  return invoke<PickaxeHit[]>("pickaxe_search_cmd", {
    repoPath,
    query,
    isRegex,
  });
}

export async function debugGitignore(
  repoPath: string,
  filePath: string
): Promise<IgnoreRuleMatch> {
  return invoke<IgnoreRuleMatch>("debug_gitignore_cmd", { repoPath, filePath });
}

export async function analyzeRepoBloat(
  repoPath: string,
  limit = 20
): Promise<BloatObject[]> {
  return invoke<BloatObject[]>("analyze_repo_bloat_cmd", { repoPath, limit });
}

export async function fetchForgePrs(
  repoPath: string
): Promise<ForgePullRequest[]> {
  return invoke<ForgePullRequest[]>("fetch_forge_prs_cmd", { repoPath });
}

export async function batchFetchRepos(
  repoPaths: string[]
): Promise<BatchFetchEntry[]> {
  return invoke<BatchFetchEntry[]>("batch_fetch_repos_cmd", { repoPaths });
}

function normalizeLoadedSettings(merged: AppSettings): AppSettings {
  let folders = Array.isArray(merged.workspaceFolders)
    ? merged.workspaceFolders.filter((f) => f && typeof f.path === "string" && f.path.trim().length > 0)
    : [];
  if (folders.length === 0) {
    const root = merged.workspacePath?.trim() || "D:\\development";
    const trimmed = root.replace(/[\\/]+$/, "");
    const segs = trimmed.split(/[\\/]/).filter(Boolean);
    const name = segs[segs.length - 1] ?? "Space";
    folders = [
      {
        id: "space-default",
        name,
        path: root,
        maxDepth: 3,
        isCollapsed: false,
      },
    ];
  }
  return {
    ...merged,
    workspacePath: folders[0]?.path ?? merged.workspacePath,
    workspaceFolders: folders,
  };
}

export async function loadAppSettings(fallback: AppSettings): Promise<AppSettings> {
  if (!isTauriRuntime()) {
    try {
      const raw = window.localStorage.getItem(LOCAL_SETTINGS_KEY);
      if (raw) {
        return normalizeLoadedSettings({
          ...fallback,
          ...(JSON.parse(raw) as Partial<AppSettings>),
        });
      }
    } catch {
      // ignore localStorage errors
    }
    return normalizeLoadedSettings(fallback);
  }
  const loaded = await invoke<Partial<AppSettings>>("settings_load");
  return normalizeLoadedSettings({
    ...fallback,
    ...loaded,
    projectAppearances: {
      ...fallback.projectAppearances,
      ...(loaded.projectAppearances ?? {}),
    },
  });
}

export async function saveAppSettings(settings: AppSettings): Promise<void> {
  if (!isTauriRuntime()) {
    try {
      window.localStorage.setItem(LOCAL_SETTINGS_KEY, JSON.stringify(settings));
    } catch {
      // ignore
    }
    return;
  }
  await invoke<void>("settings_save", { settings });
}

export async function setWindowAppearance(
  appOpacity: number,
  backdropEffect: BackdropEffect
): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke<void>("window_set_appearance", { appOpacity, backdropEffect });
}

export async function readGitConfig(
  repoPath: string | null,
  global: boolean
): Promise<GitConfigSettings> {
  return invoke<GitConfigSettings>("read_git_config_cmd", { repoPath, global });
}

export async function writeGitConfig(
  repoPath: string | null,
  global: boolean,
  config: GitConfigSettings
): Promise<MutationResult> {
  return invoke<MutationResult>("write_git_config_cmd", {
    repoPath,
    global,
    config,
  });
}

export async function getPrDetail(
  repoPath: string,
  prNumber: number
): Promise<PrDetail> {
  return invoke<PrDetail>("get_pr_detail_cmd", { repoPath, prNumber });
}

export async function getPrFileDiff(
  repoPath: string,
  prNumber: number,
  filePath: string
): Promise<FileDiffResponse> {
  return invoke<FileDiffResponse>("get_pr_file_diff_cmd", {
    repoPath,
    prNumber,
    filePath,
  });
}

export async function checkoutPr(
  repoPath: string,
  prNumber: number,
  headRef: string
): Promise<MutationResult> {
  return invoke<MutationResult>("checkout_pr_cmd", {
    repoPath,
    prNumber,
    headRef,
  });
}

export async function openPrWorktree(
  repoPath: string,
  prNumber: number,
  headRef: string,
  worktreePath: string
): Promise<MutationResult> {
  return invoke<MutationResult>("open_pr_worktree_cmd", {
    repoPath,
    prNumber,
    headRef,
    worktreePath,
  });
}

export async function updaterAppVersion(): Promise<string> {
  if (!isTauriRuntime()) return "0.4.2";
  return invoke<string>("updater_app_version");
}

export async function updaterCheck(force = false): Promise<AvailableRelease | null> {
  if (!isTauriRuntime()) return null;
  return invoke<AvailableRelease | null>("updater_check", { force });
}

export async function updaterInstallAndRestart(
  release: AvailableRelease
): Promise<void> {
  if (!isTauriRuntime()) {
    throw new Error("Auto-update is only available inside the Windows desktop app.");
  }
  await invoke<void>("updater_install_and_restart", { release });
}
