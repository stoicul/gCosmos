use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BranchRef {
    pub name: String,
    pub full_name: String,
    pub target_oid: String,
    pub is_head: bool,
    pub is_remote: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct TagRef {
    pub name: String,
    pub target_oid: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct RepoSummary {
    pub root_path: String,
    pub git_dir: String,
    pub repo_name: String,
    pub head_ref: Option<String>,
    pub head_oid: Option<String>,
    pub is_detached: bool,
    pub local_branches: Vec<BranchRef>,
    pub remote_branches: Vec<BranchRef>,
    pub tags: Vec<TagRef>,
    pub remotes: Vec<String>,
    pub dirty_count: usize,
    pub untracked_count: usize,
    pub has_index_lock: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CommitNode {
    pub oid: String,
    pub short_oid: String,
    pub parents: Vec<String>,
    pub author_name: String,
    pub author_email: String,
    pub timestamp_epoch: i64,
    pub summary: String,
    pub refs: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct GraphEdge {
    pub from_lane: usize,
    pub to_lane: usize,
    pub to_row: usize,
    pub color_index: usize,
    pub is_merge: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct GraphRow {
    pub commit: CommitNode,
    pub lane: usize,
    pub color_index: usize,
    pub edges: Vec<GraphEdge>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct GraphLayout {
    pub rows: Vec<GraphRow>,
    pub max_lanes: usize,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum FileStatusKind {
    Modified,
    Added,
    Deleted,
    Renamed,
    Untracked,
    Conflicted,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct WorkingTreeFile {
    pub path: String,
    pub status: FileStatusKind,
    pub staged: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum DryRunOutcome {
    #[serde(rename_all = "camelCase")]
    CleanMerge { tree_oid: String },
    #[serde(rename_all = "camelCase")]
    Conflicts {
        conflicted_paths: Vec<String>,
        messages: Vec<String>,
    },
    #[serde(rename_all = "camelCase")]
    Unsupported { reason: String },
    #[serde(rename_all = "camelCase")]
    Error { message: String },
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DryRunPreview {
    pub base_ref: String,
    pub head_ref: String,
    pub outcome: DryRunOutcome,
    pub duration_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct GitCommandEvent {
    pub id: String,
    pub program: String,
    pub args_redacted: Vec<String>,
    pub cwd: String,
    pub duration_ms: u64,
    pub exit_code: i32,
    pub stdout_preview: String,
    pub stderr_preview: String,
    pub timestamp_utc: String,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum CheckSeverity {
    Ok,
    Warn,
    Error,
    Info,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DoctorCheck {
    pub id: String,
    pub title: String,
    pub severity: CheckSeverity,
    pub summary: String,
    pub detail: String,
    pub suggestion: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ForgeCliStatus {
    pub name: String,
    pub installed: bool,
    pub version: Option<String>,
    pub authenticated: bool,
    pub account_hint: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DoctorReport {
    pub git_path: Option<String>,
    pub git_version: Option<String>,
    pub supports_merge_tree: bool,
    pub supports_update_refs: bool,
    pub forge_clis: Vec<ForgeCliStatus>,
    pub checks: Vec<DoctorCheck>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ProbeBenchmarkReport {
    pub repo_path: String,
    pub commit_limit: usize,
    pub commits_loaded: usize,
    pub gix_walk_ms: u64,
    pub graph_layout_ms: u64,
    pub cli_log_ms: u64,
    pub gix_status_ms: u64,
    pub cli_status_ms: u64,
    pub merge_tree_ms: Option<u64>,
    pub dirty_files_gix: usize,
    pub dirty_files_cli: usize,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum DiffLineKind {
    Context,
    Added,
    Removed,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct WordSpan {
    pub start: usize,
    pub end: usize,
    pub emphasized: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DiffLine {
    pub kind: DiffLineKind,
    pub old_line_no: Option<u32>,
    pub new_line_no: Option<u32>,
    pub content: String,
    pub spans: Vec<WordSpan>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DiffHunk {
    pub index: usize,
    pub header: String,
    pub old_start: u32,
    pub old_lines: u32,
    pub new_start: u32,
    pub new_lines: u32,
    pub lines: Vec<DiffLine>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct FileDiff {
    pub path: String,
    pub old_path: Option<String>,
    pub is_binary: bool,
    pub staged: bool,
    pub additions: usize,
    pub deletions: usize,
    pub hunks: Vec<DiffHunk>,
    pub raw_patch: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CommitChangedFile {
    pub path: String,
    pub status: String,
    pub additions: usize,
    pub deletions: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CommitDetail {
    pub commit: CommitNode,
    pub body: String,
    pub files: Vec<CommitChangedFile>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct StashEntry {
    pub index: usize,
    pub reference: String,
    pub message: String,
    pub oid: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct MutationResult {
    pub ok: bool,
    pub summary: String,
    pub command_event: GitCommandEvent,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum ZoomOrbit {
    Macro,
    Standard,
    Micro,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct MacroCapsule {
    pub id: String,
    pub count: usize,
    pub head_oid: String,
    pub tail_oid: String,
    pub start_row: usize,
    pub end_row: usize,
    pub authors: Vec<String>,
    pub summary_hint: String,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum StagingLaneKind {
    Bucket,
    Quarantine,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct StagingLane {
    pub id: String,
    pub name: String,
    pub kind: StagingLaneKind,
    pub color: String,
    pub draft_summary: String,
    pub draft_body: String,
    pub files: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotEntry {
    pub id: String,
    pub timestamp_utc: String,
    pub action_label: String,
    pub head_ref: Option<String>,
    pub head_oid: Option<String>,
    pub worktree_tree_oid: Option<String>,
    pub snapshot_ref: Option<String>,
    pub dirty_count: usize,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum ActiveOperation {
    None,
    Merge,
    Rebase,
    CherryPick,
    Revert,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ConflictBlameHint {
    pub short_oid: String,
    pub author: String,
    pub relative_time: String,
    pub summary: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum ConflictSegment {
    #[serde(rename_all = "camelCase")]
    Clean { text: String },
    #[serde(rename_all = "camelCase")]
    Conflict {
        id: String,
        start_line: usize,
        ours_label: String,
        theirs_label: String,
        ours_lines: String,
        base_lines: Option<String>,
        theirs_lines: String,
        trivial_suggestion: Option<String>,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ConflictFileDetail {
    pub path: String,
    pub segments: Vec<ConflictSegment>,
    pub conflict_count: usize,
    pub ours_blame: Option<ConflictBlameHint>,
    pub theirs_blame: Option<ConflictBlameHint>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum RebaseAction {
    Pick,
    Reword,
    Squash,
    Fixup,
    Drop,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct RebasePlanItem {
    pub oid: String,
    pub short_oid: String,
    pub author_name: String,
    pub summary: String,
    pub action: RebaseAction,
    pub new_message: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct AbsorbSuggestion {
    pub file_path: String,
    pub hunk_index: usize,
    pub hunk_header: String,
    pub target_oid: String,
    pub target_short_oid: String,
    pub target_summary: String,
}

// ============================================================================
// Phase 5 Contracts: Worktree Orbit, Stacked Branches, Submodules, LFS, Image Diff
// ============================================================================

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct WorktreeInfo {
    pub path: String,
    pub head_oid: String,
    pub branch: Option<String>,
    pub is_main: bool,
    pub is_detached: bool,
    pub is_prunable: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct StackBranchNode {
    pub name: String,
    pub parent_branch: Option<String>,
    pub ahead_of_parent: usize,
    pub is_head: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SubmoduleInfo {
    pub path: String,
    pub oid: String,
    pub status: String,
    pub describe: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct LfsStatusInfo {
    pub installed: bool,
    pub version: Option<String>,
    pub tracked_patterns: Vec<String>,
    pub tracked_files_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ImageDiffData {
    pub path: String,
    pub mime_type: String,
    pub old_data_url: Option<String>,
    pub new_data_url: Option<String>,
}

// ============================================================================
// Phase 6 Contracts: Bisect Detective, Archaeology, Bloat Radar, Forge Bridge
// ============================================================================

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BisectState {
    pub active: bool,
    pub current_oid: Option<String>,
    pub log_lines: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct FileHistoryEntry {
    pub oid: String,
    pub short_oid: String,
    pub author: String,
    pub timestamp_epoch: i64,
    pub summary: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BlameLine {
    pub line_no: usize,
    pub short_oid: String,
    pub author: String,
    pub timestamp_epoch: i64,
    pub summary: String,
    pub content: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PickaxeHit {
    pub oid: String,
    pub short_oid: String,
    pub author: String,
    pub timestamp_epoch: i64,
    pub summary: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct IgnoreRuleMatch {
    pub path: String,
    pub ignored: bool,
    pub source_file: Option<String>,
    pub line_no: Option<usize>,
    pub pattern: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BloatObject {
    pub oid: String,
    pub size_bytes: u64,
    pub path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ForgePullRequest {
    pub number: u64,
    pub title: String,
    pub state: String,
    pub head_ref: String,
    pub author: String,
    pub url: String,
    pub checks_state: String,
}
