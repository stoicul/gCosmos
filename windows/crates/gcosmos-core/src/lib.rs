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
