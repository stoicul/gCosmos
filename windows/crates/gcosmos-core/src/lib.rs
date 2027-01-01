use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BranchRef {
    pub name: String,
    pub full_name: String,
    pub target_oid: String,
    pub is_head: bool,
    pub is_remote: bool,
    #[serde(default)]
    pub last_commit_epoch: i64,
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
    #[serde(default)]
    pub last_activity_epoch: i64,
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
    /// Offsets count UTF-16 code units, matching JavaScript string indices.
    pub spans: Vec<WordSpan>,
    /// The file ends right after this line, without a trailing newline.
    #[serde(default)]
    pub no_newline: bool,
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
pub struct BranchNetSummary {
    pub base_ref: String,
    pub base_oid: String,
    pub head_oid: String,
    pub commit_count: usize,
    pub files: Vec<CommitChangedFile>,
    pub total_additions: usize,
    pub total_deletions: usize,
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
        /// True when that side removed the block entirely (as opposed to leaving one blank line).
        #[serde(default)]
        ours_empty: bool,
        #[serde(default)]
        theirs_empty: bool,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ConflictFileDetail {
    pub path: String,
    pub segments: Vec<ConflictSegment>,
    pub conflict_count: usize,
    /// False for binary files and "deleted on one side" conflicts, which can only be resolved by
    /// picking a whole side.
    pub text_resolvable: bool,
    pub ours_exists: bool,
    pub theirs_exists: bool,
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
    #[serde(default)]
    pub dirty_count: usize,
    #[serde(default)]
    pub last_activity_epoch: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct StackBranchNode {
    pub name: String,
    pub parent_branch: Option<String>,
    /// The user linked this parent; otherwise it is only the trunk used for the ahead count.
    pub parent_linked: bool,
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
    #[serde(default)]
    pub base_ref: String,
    #[serde(default)]
    pub is_draft: bool,
    #[serde(default)]
    pub additions: u64,
    #[serde(default)]
    pub deletions: u64,
    #[serde(default)]
    pub changed_files: u64,
    #[serde(default)]
    pub review_decision: String,
    #[serde(default)]
    pub updated_at: String,
    #[serde(default)]
    pub body: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PrCheckItem {
    pub name: String,
    pub status: String,
    pub conclusion: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PrDetail {
    pub pr: ForgePullRequest,
    pub checks: Vec<PrCheckItem>,
    pub files: Vec<CommitChangedFile>,
}

// ============================================================================
// Settings & Git Configuration Contracts
// ============================================================================

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub struct GitConfigSettings {
    pub scope: String,
    pub user_name: Option<String>,
    pub user_email: Option<String>,
    pub default_branch: Option<String>,
    pub pull_rebase: Option<String>,
    pub fetch_prune: Option<String>,
    pub core_autocrlf: Option<String>,
    pub commit_gpgsign: Option<String>,
    pub push_auto_setup_remote: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Default)]
#[serde(rename_all = "camelCase")]
pub struct ProjectAppearanceOverride {
    #[serde(default)]
    pub theme_id: Option<String>,
    #[serde(default)]
    pub accent_color: Option<String>,
    #[serde(default)]
    pub surface_opacity: Option<f32>,
    #[serde(default)]
    pub ambient_effect: Option<String>,
    #[serde(default)]
    pub ambient_effect_intensity: Option<f32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct WorkspaceFolder {
    pub id: String,
    pub name: String,
    pub path: String,
    #[serde(default = "default_max_depth")]
    pub max_depth: usize,
    #[serde(default)]
    pub is_collapsed: bool,
}

fn default_max_depth() -> usize {
    3
}

impl WorkspaceFolder {
    pub fn from_path(path: impl Into<String>) -> Self {
        let p = path.into();
        let trimmed = p.trim_end_matches(&['/', '\\'][..]);
        let name = std::path::Path::new(trimmed)
            .file_name()
            .and_then(|s| s.to_str())
            .filter(|s| !s.is_empty())
            .unwrap_or("Space")
            .to_string();
        Self {
            id: format!("space-{}", name.to_lowercase().replace(' ', "-")),
            name,
            path: p,
            max_depth: 3,
            is_collapsed: false,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase", default)]
pub struct AppSettings {
    pub theme: String,
    pub accent_color: Option<String>,
    pub surface_opacity: f32,
    pub backdrop_effect: String,
    pub translucent_chrome: bool,
    pub ambient_effect: String,
    pub ambient_effect_intensity: f32,
    pub mono_font_size: u16,
    pub workspace_path: String,
    pub workspace_folders: Vec<WorkspaceFolder>,
    pub commit_limit: usize,
    pub auto_load_prs_and_worktrees: bool,
    pub auto_fetch_minutes: u32,
    pub default_pull_rebase: bool,
    pub default_diff_mode: String,
    pub preferred_terminal: String,
    pub sidebar_collapsed: bool,
    pub live_follow_enabled: bool,
    pub graph_scope: String,
    pub zoom_orbit: String,
    pub inspector_visible: bool,
    pub last_project_root: Option<String>,
    pub project_appearances: BTreeMap<String, ProjectAppearanceOverride>,
}

impl AppSettings {
    pub fn normalized(mut self) -> Self {
        if self.workspace_folders.is_empty() {
            let root = if self.workspace_path.trim().is_empty() {
                r"D:\development".to_string()
            } else {
                self.workspace_path.clone()
            };
            self.workspace_folders.push(WorkspaceFolder::from_path(root));
        }
        if let Some(first) = self.workspace_folders.first() {
            self.workspace_path = first.path.clone();
        }
        self.graph_scope = match self.graph_scope.to_lowercase().as_str() {
            "current" => "current".to_string(),
            "all" => "all".to_string(),
            _ => "local".to_string(),
        };
        self.zoom_orbit = match self.zoom_orbit.to_lowercase().as_str() {
            "macro" => "macro".to_string(),
            "micro" => "micro".to_string(),
            _ => "standard".to_string(),
        };
        self
    }

    /// Parses settings leniently field-by-field so a single malformed or cross-platform
    /// property never discards the user's remaining persisted settings.
    pub fn from_json_lenient(raw: &str) -> Self {
        if let Ok(parsed) = serde_json::from_str::<AppSettings>(raw) {
            return parsed.normalized();
        }
        let Ok(serde_json::Value::Object(map)) = serde_json::from_str::<serde_json::Value>(raw) else {
            return AppSettings::default().normalized();
        };
        let mut s = AppSettings::default();
        if let Some(v) = map.get("theme").and_then(|v| v.as_str()) {
            s.theme = v.to_string();
        }
        if let Some(v) = map.get("accentColor") {
            s.accent_color = v.as_str().map(|x| x.to_string());
        }
        if let Some(v) = map.get("surfaceOpacity").and_then(|v| v.as_f64()) {
            s.surface_opacity = v as f32;
        }
        if let Some(v) = map.get("backdropEffect").and_then(|v| v.as_str()) {
            s.backdrop_effect = v.to_string();
        }
        if let Some(v) = map.get("translucentChrome").and_then(|v| v.as_bool()) {
            s.translucent_chrome = v;
        }
        if let Some(v) = map.get("ambientEffect").and_then(|v| v.as_str()) {
            s.ambient_effect = v.to_string();
        }
        if let Some(v) = map.get("ambientEffectIntensity").and_then(|v| v.as_f64()) {
            s.ambient_effect_intensity = v as f32;
        }
        if let Some(v) = map.get("monoFontSize").and_then(|v| v.as_f64()) {
            s.mono_font_size = v.round().clamp(10.0, 24.0) as u16;
        }
        if let Some(v) = map.get("workspacePath").and_then(|v| v.as_str()) {
            s.workspace_path = v.to_string();
        }
        if let Some(v) = map.get("workspaceFolders") {
            if let Ok(folders) = serde_json::from_value::<Vec<WorkspaceFolder>>(v.clone()) {
                s.workspace_folders = folders;
            }
        }
        if let Some(v) = map.get("commitLimit").and_then(|v| v.as_f64()) {
            s.commit_limit = v.round().clamp(50.0, 5000.0) as usize;
        }
        if let Some(v) = map.get("autoLoadPrsAndWorktrees").and_then(|v| v.as_bool()) {
            s.auto_load_prs_and_worktrees = v;
        }
        if let Some(v) = map.get("autoFetchMinutes").and_then(|v| v.as_f64()) {
            s.auto_fetch_minutes = v.round().max(0.0) as u32;
        }
        if let Some(v) = map.get("defaultPullRebase").and_then(|v| v.as_bool()) {
            s.default_pull_rebase = v;
        }
        if let Some(v) = map.get("defaultDiffMode").and_then(|v| v.as_str()) {
            s.default_diff_mode = v.to_string();
        }
        if let Some(v) = map.get("preferredTerminal").and_then(|v| v.as_str()) {
            s.preferred_terminal = v.to_string();
        }
        if let Some(v) = map.get("sidebarCollapsed").and_then(|v| v.as_bool()) {
            s.sidebar_collapsed = v;
        }
        if let Some(v) = map.get("liveFollowEnabled").and_then(|v| v.as_bool()) {
            s.live_follow_enabled = v;
        }
        if let Some(v) = map.get("graphScope").and_then(|v| v.as_str()) {
            s.graph_scope = v.to_string();
        }
        if let Some(v) = map.get("zoomOrbit").and_then(|v| v.as_str()) {
            s.zoom_orbit = v.to_string();
        }
        if let Some(v) = map.get("inspectorVisible").and_then(|v| v.as_bool()) {
            s.inspector_visible = v;
        }
        if let Some(v) = map.get("lastProjectRoot") {
            s.last_project_root = v.as_str().map(|x| x.to_string());
        }
        if let Some(v) = map.get("projectAppearances") {
            if let Ok(map_app) = serde_json::from_value::<BTreeMap<String, ProjectAppearanceOverride>>(v.clone()) {
                s.project_appearances = map_app;
            }
        }
        s.normalized()
    }
}

impl Default for AppSettings {
    fn default() -> Self {
        let default_path = r"D:\development".to_string();
        Self {
            theme: "gcosmos-obsidian".to_string(),
            accent_color: None,
            surface_opacity: 1.0,
            backdrop_effect: "none".to_string(),
            translucent_chrome: false,
            ambient_effect: "none".to_string(),
            ambient_effect_intensity: 0.55,
            mono_font_size: 12,
            workspace_path: default_path.clone(),
            workspace_folders: vec![WorkspaceFolder {
                id: "space-default".to_string(),
                name: "development".to_string(),
                path: default_path,
                max_depth: 3,
                is_collapsed: false,
            }],
            commit_limit: 300,
            auto_load_prs_and_worktrees: true,
            auto_fetch_minutes: 0,
            default_pull_rebase: false,
            default_diff_mode: "unified".to_string(),
            preferred_terminal: "tcosmos".to_string(),
            sidebar_collapsed: false,
            live_follow_enabled: true,
            graph_scope: "local".to_string(),
            zoom_orbit: "standard".to_string(),
            inspector_visible: true,
            last_project_root: None,
            project_appearances: BTreeMap::new(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn app_settings_defaults_and_project_overrides_round_trip() {
        let from_empty: AppSettings = serde_json::from_str::<AppSettings>("{}")
            .expect("deserialize empty json")
            .normalized();
        assert_eq!(from_empty.theme, "gcosmos-obsidian");
        assert_eq!(from_empty.surface_opacity, 1.0);
        assert_eq!(from_empty.backdrop_effect, "none");
        assert!(!from_empty.translucent_chrome);
        assert_eq!(from_empty.ambient_effect, "none");
        assert!((from_empty.ambient_effect_intensity - 0.55).abs() < 1e-5);
        assert_eq!(from_empty.mono_font_size, 12);
        assert_eq!(from_empty.workspace_path, r"D:\development");
        assert_eq!(from_empty.workspace_folders.len(), 1);
        assert_eq!(from_empty.commit_limit, 300);
        assert!(from_empty.auto_load_prs_and_worktrees);
        assert_eq!(from_empty.auto_fetch_minutes, 0);
        assert!(!from_empty.default_pull_rebase);
        assert_eq!(from_empty.default_diff_mode, "unified");
        assert_eq!(from_empty.preferred_terminal, "tcosmos");
        assert!(!from_empty.sidebar_collapsed);
        assert!(from_empty.project_appearances.is_empty());

        let legacy_json = r#"{"workspacePath":"E:\\repos\\work","theme":"dracula"}"#;
        let mut legacy: AppSettings = serde_json::from_str(legacy_json).expect("legacy json");
        legacy.workspace_folders.clear();
        let migrated = legacy.normalized();
        assert_eq!(migrated.workspace_folders.len(), 1);
        assert_eq!(migrated.workspace_folders[0].path, r"E:\repos\work");
        assert_eq!(migrated.workspace_folders[0].name, "work");

        let mut settings = from_empty;
        settings.theme = "winter-frost".to_string();
        settings.ambient_effect = "snowfall".to_string();
        settings.project_appearances.insert(
            "d:/development/tcosmos".to_string(),
            ProjectAppearanceOverride {
                theme_id: Some("tokyo-night".to_string()),
                accent_color: Some("#38bdf8".to_string()),
                surface_opacity: Some(0.85),
                ambient_effect: Some("snowfall".to_string()),
                ambient_effect_intensity: Some(0.7),
            },
        );
        let serialized = serde_json::to_string(&settings).expect("serialize settings");
        let round_tripped: AppSettings = serde_json::from_str(&serialized).expect("round trip");
        assert_eq!(round_tripped, settings);

        // Lenient parser preserves valid fields even when monoFontSize is float from macOS
        let mac_cross = r#"{"theme":"dracula","monoFontSize":14.0,"liveFollowEnabled":false,"graphScope":"All","lastProjectRoot":"/Users/dev/repo"}"#;
        let lenient = AppSettings::from_json_lenient(mac_cross);
        assert_eq!(lenient.theme, "dracula");
        assert_eq!(lenient.mono_font_size, 14);
        assert!(!lenient.live_follow_enabled);
        assert_eq!(lenient.graph_scope, "all");
        assert_eq!(lenient.last_project_root.as_deref(), Some("/Users/dev/repo"));
    }
}
