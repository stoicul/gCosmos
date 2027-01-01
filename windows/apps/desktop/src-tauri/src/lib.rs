use std::collections::BTreeMap;
use std::path::PathBuf;
use std::time::Instant;

mod updater;

use chrono::Utc;
use gcosmos_core::{
    AbsorbSuggestion, ActiveOperation, AppSettings, BisectState, BlameLine, BloatObject,
    CommitDetail, ConflictFileDetail, DoctorReport, DryRunPreview, FileDiff, FileHistoryEntry,
    ForgePullRequest, GitCommandEvent, GitConfigSettings, GraphLayout, IgnoreRuleMatch,
    ImageDiffData, LfsStatusInfo, MacroCapsule, MutationResult, PickaxeHit, PrDetail,
    BranchNetSummary, RebasePlanItem, RepoSummary, SnapshotEntry, StackBranchNode, StagingLane, StashEntry,
    SubmoduleInfo, WorkingTreeFile, WorkspaceFolder, WorktreeInfo,
};
use gcosmos_diagnostics::run_doctor;
use gcosmos_diff::{build_hunk_patch, build_line_selection_patch};
use gcosmos_git_cli::{
    abort_active_operation, add_worktree, analyze_repo_bloat, analyze_smart_absorb,
    apply_absorb_fixups, apply_patch_to_index, apply_stash, batch_fetch_repos, bisect_mark,
    bisect_reset, bisect_start, blame_file, checkout_branch, checkout_pr, cherry_pick_commit,
    clone_repository, continue_active_operation, create_branch, create_commit, create_stash,
    create_tag, debug_gitignore, delete_branch, delete_tag, detect_active_operation,
    detect_branch_stacks, diff_commit_file, diff_range_file, diff_working_file, discard_file, drop_stash,
    dry_run_merge_tree, execute_visual_rebase, fetch_forge_prs, fetch_remote, file_history,
    get_bisect_state, get_pr_detail, get_pr_file_diff, init_repository, inspect_lfs, lfs_pull,
    list_conflicted_files, list_rebase_plan, list_stashes, list_submodules, list_worktrees,
    merge_branch, open_external_app, open_pr_worktree, pickaxe_search, prune_worktrees,
    pull_current, push_current, read_branch_net_summary, read_commit_detail, read_conflict_file_detail,
    read_file_at_commit, read_git_config_settings, read_image_diff_data, remove_worktree,
    restack_cascade, resolve_conflict_with_side, revert_commit, save_resolved_conflict, set_stack_parent, stage_all,
    stage_files, unstage_all, unstage_files, update_submodules, write_git_config_settings,
};
use gcosmos_git_read::{
    read_commits_scoped, read_repo_summary, read_repo_summary_lightweight, read_working_tree_status,
};
use gcosmos_graph::{compute_macro_capsules, layout_commits};
use gcosmos_snapshot::lanes::{
    assign_file_to_lane, commit_lane, delete_lane, load_lanes, quarantined_files, upsert_lane,
};
use gcosmos_snapshot::time_machine::{capture_snapshot, list_snapshots, restore_snapshot};
use gcosmos_snapshot::write_atomic;
use serde::Serialize;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::Manager;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RepoObservatoryPayload {
    pub summary: RepoSummary,
    pub layout: GraphLayout,
    pub macro_capsules: Vec<MacroCapsule>,
    pub working_tree: Vec<WorkingTreeFile>,
    pub stashes: Vec<StashEntry>,
    pub lanes: Vec<StagingLane>,
    pub snapshots: Vec<SnapshotEntry>,
    pub active_operation: ActiveOperation,
    pub conflicted_files: Vec<String>,
    pub command_events: Vec<GitCommandEvent>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DryRunResponse {
    pub preview: DryRunPreview,
    pub command_event: GitCommandEvent,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FileDiffResponse {
    pub diff: FileDiff,
    pub command_event: GitCommandEvent,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CommitDetailResponse {
    pub detail: CommitDetail,
    pub command_event: GitCommandEvent,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ConflictDetailResponse {
    pub detail: ConflictFileDetail,
    pub command_event: GitCommandEvent,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BatchFetchEntry {
    pub repo_path: String,
    pub ok: bool,
    pub message: String,
}

async fn run_blocking<F, T>(f: F) -> Result<T, String>
where
    F: FnOnce() -> Result<T, String> + Send + 'static,
    T: Send + 'static,
{
    tauri::async_runtime::spawn_blocking(f)
        .await
        .map_err(|e| format!("Background task failed: {e}"))?
}

#[tauri::command]
async fn run_git_doctor(repo_path: Option<String>) -> Result<DoctorReport, String> {
    run_blocking(move || {
        let path_buf = repo_path.as_deref().map(PathBuf::from);
        Ok(run_doctor(path_buf.as_deref()))
    })
    .await
}

#[tauri::command]
async fn open_repo_observatory(
    repo_path: String,
    commit_limit: Option<usize>,
    scope: Option<String>,
) -> Result<RepoObservatoryPayload, String> {
    run_blocking(move || {
        let path = PathBuf::from(&repo_path);
        let limit = commit_limit.unwrap_or(300).clamp(1, 5000);
        let started = Instant::now();
        let scope_str = scope.as_deref().unwrap_or("local");

        let summary = read_repo_summary(&path).map_err(|e| e.to_string())?;
        let commits = read_commits_scoped(&path, limit, scope_str).map_err(|e| e.to_string())?;
        let layout = layout_commits(&commits);
        let macro_capsules = compute_macro_capsules(&layout);
        let working_tree = read_working_tree_status(&path).map_err(|e| e.to_string())?;
        let (stashes, _) = list_stashes(&path).unwrap_or_else(|_| {
            (
                Vec::new(),
                GitCommandEvent {
                    id: String::new(),
                    program: String::new(),
                    args_redacted: Vec::new(),
                    cwd: String::new(),
                    duration_ms: 0,
                    exit_code: 0,
                    stdout_preview: String::new(),
                    stderr_preview: String::new(),
                    timestamp_utc: String::new(),
                },
            )
        });
        let lanes = load_lanes(&path).unwrap_or_default();
        let snapshots = list_snapshots(&path).unwrap_or_default();
        let active_operation = detect_active_operation(&path);
        let conflicted_files = list_conflicted_files(&path);
        let duration_ms = started.elapsed().as_millis() as u64;

        let command_events = vec![GitCommandEvent {
            id: format!("gix-open-{}", Utc::now().timestamp_millis()),
            program: "gix (embedded)".to_string(),
            args_redacted: vec![
                "summary".to_string(),
                format!("rev-walk --limit {limit}"),
                "status".to_string(),
            ],
            cwd: summary.root_path.clone(),
            duration_ms,
            exit_code: 0,
            stdout_preview: format!(
                "Loaded {} commits ({} capsules), {} dirty files, {} snapshots",
                layout.rows.len(),
                macro_capsules.len(),
                working_tree.len(),
                snapshots.len()
            ),
            stderr_preview: String::new(),
            timestamp_utc: Utc::now().to_rfc3339(),
        }];

        Ok(RepoObservatoryPayload {
            summary,
            layout,
            macro_capsules,
            working_tree,
            stashes,
            lanes,
            snapshots,
            active_operation,
            conflicted_files,
            command_events,
        })
    })
    .await
}

#[tauri::command]
async fn dry_run_merge(
    repo_path: String,
    base_ref: String,
    head_ref: String,
) -> Result<DryRunResponse, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (preview, command_event) =
            dry_run_merge_tree(&path, &base_ref, &head_ref).map_err(|e| e.to_string())?;
        Ok(DryRunResponse {
            preview,
            command_event,
        })
    })
    .await
}

fn is_ignored_scan_dir(name: &str) -> bool {
    let lower = name.to_lowercase();
    matches!(
        lower.as_str(),
        ".git"
            | "node_modules"
            | "target"
            | ".build"
            | "dist"
            | "build"
            | "bin"
            | "obj"
            | ".venv"
            | "venv"
            | ".cache"
            | ".idea"
            | ".vscode"
            | ".next"
            | ".turbo"
            | "__pycache__"
    ) || lower.starts_with('.')
}

fn scan_directory_recursive(
    dir: &std::path::Path,
    depth: usize,
    max_depth: usize,
    repos: &mut Vec<RepoSummary>,
    visited_canonical: &mut std::collections::HashSet<String>,
) {
    if repos.len() >= 120 {
        return;
    }

    // Check if `dir` itself is a primary git repo (`.git` directory or worktree root at depth 0)
    let dot_git = dir.join(".git");
    let is_primary_repo = dot_git.is_dir();
    if is_primary_repo || (depth == 0 && dot_git.exists()) {
        if let Ok(summary) = read_repo_summary_lightweight(dir) {
            let key = summary.root_path.replace('\\', "/").to_lowercase();
            if visited_canonical.insert(key) {
                repos.push(summary);
            }
        }
        // Do not descend inside a repository looking for nested repos.
        if depth > 0 || is_primary_repo {
            return;
        }
    }

    if depth >= max_depth {
        return;
    }

    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    let mut subdirs: Vec<PathBuf> = entries
        .flatten()
        .filter_map(|e| {
            let p = e.path();
            if !p.is_dir() {
                return None;
            }
            let name = e.file_name();
            let name_str = name.to_string_lossy();
            if is_ignored_scan_dir(&name_str) {
                return None;
            }
            Some(p)
        })
        .collect();

    subdirs.sort();
    for sub in subdirs {
        if repos.len() >= 120 {
            break;
        }
        scan_directory_recursive(&sub, depth + 1, max_depth, repos, visited_canonical);
    }
}

fn scan_repos_blocking(root_path: &str, max_depth: usize) -> Result<Vec<RepoSummary>, String> {
    let root = PathBuf::from(root_path);
    if !root.exists() {
        return Err(format!("Folder does not exist: {root_path}"));
    }
    let clamped_depth = max_depth.clamp(1, 6);
    let mut repos = Vec::new();
    let mut visited = std::collections::HashSet::new();
    scan_directory_recursive(&root, 0, clamped_depth, &mut repos, &mut visited);
    repos.sort_by(|a, b| a.repo_name.to_lowercase().cmp(&b.repo_name.to_lowercase()));
    Ok(repos)
}

#[tauri::command]
async fn scan_workspace_repos(
    root_path: String,
    max_depth: Option<usize>,
) -> Result<Vec<RepoSummary>, String> {
    run_blocking(move || scan_repos_blocking(&root_path, max_depth.unwrap_or(3))).await
}

#[tauri::command]
async fn scan_workspace_folders(
    folders: Vec<WorkspaceFolder>,
) -> Result<BTreeMap<String, Vec<RepoSummary>>, String> {
    run_blocking(move || {
        let mut out = BTreeMap::new();
        for folder in folders {
            let repos = scan_repos_blocking(&folder.path, folder.max_depth).unwrap_or_default();
            out.insert(folder.id, repos);
        }
        Ok(out)
    })
    .await
}

#[tauri::command]
async fn pick_folder_dialog(initial_path: Option<String>) -> Result<Option<String>, String> {
    run_blocking(move || {
        #[cfg(target_os = "windows")]
        {
            use std::os::windows::process::CommandExt;
            let init = initial_path
                .unwrap_or_default()
                .replace('\'', "''");
            let script = format!(
                r#"[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
$dlg.Description = 'Select Space / Workspace Folder for gCosmos'
$dlg.ShowNewFolderButton = $false
$initPath = '{init}'
if ($initPath -and (Test-Path -LiteralPath $initPath)) {{ $dlg.SelectedPath = $initPath }}
$owner = New-Object System.Windows.Forms.Form -Property @{{ TopMost = $true }}
if ($dlg.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) {{
  Write-Output $dlg.SelectedPath
}}
$owner.Dispose()"#
            );
            let out = std::process::Command::new("powershell.exe")
                .creation_flags(0x0800_0000)
                .args(["-NoProfile", "-NonInteractive", "-STA", "-Command", &script])
                .output()
                .map_err(|e| format!("Failed to open folder dialog: {e}"))?;
            let chosen = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if chosen.is_empty() {
                Ok(None)
            } else {
                Ok(Some(chosen))
            }
        }
        #[cfg(not(target_os = "windows"))]
        {
            let _ = initial_path;
            Ok(None)
        }
    })
    .await
}

#[tauri::command]
async fn get_working_file_diff(
    repo_path: String,
    file_path: String,
    staged: bool,
    is_untracked: bool,
) -> Result<FileDiffResponse, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (diff, command_event) =
            diff_working_file(&path, &file_path, staged, is_untracked)
                .map_err(|e| e.to_string())?;
        Ok(FileDiffResponse {
            diff,
            command_event,
        })
    })
    .await
}

#[tauri::command]
async fn get_commit_detail(
    repo_path: String,
    oid: String,
) -> Result<CommitDetailResponse, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (detail, command_event) =
            read_commit_detail(&path, &oid).map_err(|e| e.to_string())?;
        Ok(CommitDetailResponse {
            detail,
            command_event,
        })
    })
    .await
}

#[tauri::command]
async fn get_commit_file_diff(
    repo_path: String,
    oid: String,
    file_path: String,
    full_context: Option<bool>,
) -> Result<FileDiffResponse, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (diff, command_event) =
            diff_commit_file(&path, &oid, &file_path, full_context.unwrap_or(false))
                .map_err(|e| e.to_string())?;
        Ok(FileDiffResponse {
            diff,
            command_event,
        })
    })
    .await
}

#[tauri::command]
async fn get_branch_net_summary(
    repo_path: String,
) -> Result<Option<BranchNetSummary>, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        read_branch_net_summary(&path).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn get_range_file_diff(
    repo_path: String,
    base_oid: String,
    head_oid: String,
    file_path: String,
) -> Result<FileDiffResponse, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (diff, command_event) =
            diff_range_file(&path, &base_oid, &head_oid, &file_path).map_err(|e| e.to_string())?;
        Ok(FileDiffResponse {
            diff,
            command_event,
        })
    })
    .await
}

#[tauri::command]
async fn stage_files_cmd(repo_path: String, paths: Vec<String>) -> Result<MutationResult, String> {
    run_blocking(move || stage_files(&PathBuf::from(repo_path), &paths).map_err(|e| e.to_string()))
        .await
}

#[tauri::command]
async fn unstage_files_cmd(
    repo_path: String,
    paths: Vec<String>,
) -> Result<MutationResult, String> {
    run_blocking(move || unstage_files(&PathBuf::from(repo_path), &paths).map_err(|e| e.to_string()))
        .await
}

#[tauri::command]
async fn stage_all_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || stage_all(&PathBuf::from(repo_path)).map_err(|e| e.to_string())).await
}

#[tauri::command]
async fn stage_all_safe_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let shielded = quarantined_files(&path);
        if shielded.is_empty() {
            return stage_all(&path).map_err(|e| e.to_string());
        }
        let wt = read_working_tree_status(&path).map_err(|e| e.to_string())?;
        let to_stage: Vec<String> = wt
            .into_iter()
            .filter(|f| !f.staged && !shielded.contains(&f.path))
            .map(|f| f.path)
            .collect();
        if to_stage.is_empty() {
            return Err(format!(
                "No non-quarantined unstaged files to stage ({} shielded in Quarantine)",
                shielded.len()
            ));
        }
        stage_files(&path, &to_stage).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn unstage_all_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || unstage_all(&PathBuf::from(repo_path)).map_err(|e| e.to_string())).await
}

#[tauri::command]
async fn discard_file_cmd(
    repo_path: String,
    file_path: String,
    is_untracked: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        capture_snapshot(&path, &format!("Before discarding {file_path}")).map_err(|e| {
            format!("Nothing was discarded, because the safety snapshot failed: {e}")
        })?;
        discard_file(&path, &file_path, is_untracked).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn stage_hunk_cmd(
    repo_path: String,
    file_path: String,
    staged: bool,
    hunk_index: usize,
    reverse: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (diff, _) =
            diff_working_file(&path, &file_path, staged, false).map_err(|e| e.to_string())?;
        let patch = build_hunk_patch(&diff, hunk_index)
            .ok_or_else(|| format!("Hunk {hunk_index} not found in {file_path}"))?;
        apply_patch_to_index(&path, &patch, reverse).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn stage_lines_cmd(
    repo_path: String,
    file_path: String,
    staged: bool,
    hunk_index: usize,
    selected_indices: Vec<usize>,
    reverse: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (diff, _) =
            diff_working_file(&path, &file_path, staged, false).map_err(|e| e.to_string())?;
        let patch = build_line_selection_patch(&diff, hunk_index, &selected_indices, reverse)
            .ok_or_else(|| "No valid diff lines selected".to_string())?;
        apply_patch_to_index(&path, &patch, reverse).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn commit_changes_cmd(
    repo_path: String,
    summary: String,
    body: Option<String>,
    amend: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let label = if amend {
            format!("Before amending '{}'", summary.trim())
        } else {
            format!("Before commit '{}'", summary.trim())
        };
        let _ = capture_snapshot(&path, &label);
        create_commit(&path, &summary, body.as_deref(), amend).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn checkout_branch_cmd(
    repo_path: String,
    branch_name: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        checkout_branch(&PathBuf::from(repo_path), &branch_name).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn create_branch_cmd(
    repo_path: String,
    name: String,
    start_point: Option<String>,
    checkout: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        create_branch(
            &PathBuf::from(repo_path),
            &name,
            start_point.as_deref(),
            checkout,
        )
        .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn delete_branch_cmd(
    repo_path: String,
    name: String,
    force: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, &format!("Before deleting branch {name}"));
        delete_branch(&path, &name, force).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn merge_branch_cmd(
    repo_path: String,
    source_ref: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, &format!("Before merging {source_ref}"));
        merge_branch(&path, &source_ref).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn cherry_pick_cmd(repo_path: String, oid: String) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, &format!("Before cherry-pick {}", &oid[..oid.len().min(7)]));
        cherry_pick_commit(&path, &oid).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn revert_commit_cmd(repo_path: String, oid: String) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, &format!("Before revert {}", &oid[..oid.len().min(7)]));
        revert_commit(&path, &oid).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn create_tag_cmd(
    repo_path: String,
    name: String,
    target_oid: Option<String>,
    message: Option<String>,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        create_tag(
            &PathBuf::from(repo_path),
            &name,
            target_oid.as_deref(),
            message.as_deref(),
        )
        .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn delete_tag_cmd(repo_path: String, name: String) -> Result<MutationResult, String> {
    run_blocking(move || delete_tag(&PathBuf::from(repo_path), &name).map_err(|e| e.to_string()))
        .await
}

#[tauri::command]
async fn fetch_cmd(repo_path: String, remote: Option<String>) -> Result<MutationResult, String> {
    run_blocking(move || {
        fetch_remote(&PathBuf::from(repo_path), remote.as_deref()).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn pull_cmd(repo_path: String, rebase: bool) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, "Before pull");
        pull_current(&path, rebase).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn push_cmd(repo_path: String, force_with_lease: bool) -> Result<MutationResult, String> {
    run_blocking(move || {
        push_current(&PathBuf::from(repo_path), force_with_lease).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn create_stash_cmd(
    repo_path: String,
    message: Option<String>,
    include_untracked: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        create_stash(
            &PathBuf::from(repo_path),
            message.as_deref(),
            include_untracked,
        )
        .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn apply_stash_cmd(
    repo_path: String,
    stash_ref: String,
    pop: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        if pop {
            let _ = capture_snapshot(&path, &format!("Before popping {stash_ref}"));
        }
        apply_stash(&path, &stash_ref, pop).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn drop_stash_cmd(repo_path: String, stash_ref: String) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, &format!("Before dropping {stash_ref}"));
        drop_stash(&path, &stash_ref).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn clone_repo_cmd(url: String, destination: String) -> Result<MutationResult, String> {
    run_blocking(move || {
        clone_repository(&url, &PathBuf::from(destination)).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn init_repo_cmd(path: String) -> Result<MutationResult, String> {
    run_blocking(move || init_repository(&PathBuf::from(path)).map_err(|e| e.to_string())).await
}

// ============================================================================
// Phase 3 Commands: Time Machine & Smart Staging Lanes
// ============================================================================

#[tauri::command]
async fn capture_snapshot_cmd(repo_path: String, label: String) -> Result<SnapshotEntry, String> {
    run_blocking(move || {
        capture_snapshot(&PathBuf::from(repo_path), &label).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn restore_snapshot_cmd(
    repo_path: String,
    snapshot_id: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        restore_snapshot(&PathBuf::from(repo_path), &snapshot_id).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn upsert_staging_lane_cmd(
    repo_path: String,
    lane: StagingLane,
) -> Result<Vec<StagingLane>, String> {
    run_blocking(move || upsert_lane(&PathBuf::from(repo_path), lane).map_err(|e| e.to_string()))
        .await
}

#[tauri::command]
async fn delete_staging_lane_cmd(
    repo_path: String,
    lane_id: String,
) -> Result<Vec<StagingLane>, String> {
    run_blocking(move || delete_lane(&PathBuf::from(repo_path), &lane_id).map_err(|e| e.to_string()))
        .await
}

#[tauri::command]
async fn assign_file_to_lane_cmd(
    repo_path: String,
    lane_id: Option<String>,
    file_path: String,
) -> Result<Vec<StagingLane>, String> {
    run_blocking(move || {
        assign_file_to_lane(&PathBuf::from(repo_path), lane_id.as_deref(), &file_path)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn commit_lane_cmd(
    repo_path: String,
    lane_id: String,
    summary: String,
    body: Option<String>,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        commit_lane(
            &PathBuf::from(repo_path),
            &lane_id,
            &summary,
            body.as_deref(),
        )
        .map_err(|e| e.to_string())
    })
    .await
}

// ============================================================================
// Phase 4 Commands: Block-Lego Conflicts, Visual Rebase & Smart Absorb
// ============================================================================

#[tauri::command]
async fn get_conflict_file_cmd(
    repo_path: String,
    file_path: String,
) -> Result<ConflictDetailResponse, String> {
    run_blocking(move || {
        let (detail, command_event) =
            read_conflict_file_detail(&PathBuf::from(repo_path), &file_path)
                .map_err(|e| e.to_string())?;
        Ok(ConflictDetailResponse {
            detail,
            command_event,
        })
    })
    .await
}

#[tauri::command]
async fn resolve_conflict_side_cmd(
    repo_path: String,
    file_path: String,
    use_theirs: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        resolve_conflict_with_side(&PathBuf::from(repo_path), &file_path, use_theirs)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn resolve_conflict_file_cmd(
    repo_path: String,
    file_path: String,
    resolved_content: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        save_resolved_conflict(&PathBuf::from(repo_path), &file_path, &resolved_content)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn continue_operation_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || continue_active_operation(&PathBuf::from(repo_path)).map_err(|e| e.to_string()))
        .await
}

#[tauri::command]
async fn abort_operation_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, "Before aborting active operation");
        abort_active_operation(&path).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn get_rebase_plan_cmd(
    repo_path: String,
    onto_ref: String,
) -> Result<Vec<RebasePlanItem>, String> {
    run_blocking(move || {
        list_rebase_plan(&PathBuf::from(repo_path), &onto_ref)
            .map(|(items, _)| items)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn execute_rebase_plan_cmd(
    repo_path: String,
    onto_ref: String,
    items: Vec<RebasePlanItem>,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, &format!("Before Visual Rebase onto {onto_ref}"));
        execute_visual_rebase(&path, &onto_ref, &items).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn analyze_absorb_cmd(
    repo_path: String,
    base_ref: String,
) -> Result<Vec<AbsorbSuggestion>, String> {
    run_blocking(move || {
        analyze_smart_absorb(&PathBuf::from(repo_path), &base_ref)
            .map(|(s, _)| s)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn apply_absorb_cmd(
    repo_path: String,
    suggestions: Vec<AbsorbSuggestion>,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, "Before Smart Hunk Absorb");
        apply_absorb_fixups(&path, &suggestions).map_err(|e| e.to_string())
    })
    .await
}

// ============================================================================
// Phase 5 Commands: Worktree Orbit, Stacks, Submodules, LFS & Image Diff
// ============================================================================

#[tauri::command]
async fn list_worktrees_cmd(repo_path: String) -> Result<Vec<WorktreeInfo>, String> {
    run_blocking(move || {
        list_worktrees(&PathBuf::from(repo_path))
            .map(|(w, _)| w)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn add_worktree_cmd(
    repo_path: String,
    worktree_path: String,
    branch: String,
    create_new: bool,
    start_point: Option<String>,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        add_worktree(
            &PathBuf::from(repo_path),
            &PathBuf::from(worktree_path),
            &branch,
            create_new,
            start_point.as_deref(),
        )
        .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn remove_worktree_cmd(
    repo_path: String,
    worktree_path: String,
    force: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        remove_worktree(&PathBuf::from(repo_path), &PathBuf::from(worktree_path), force)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn prune_worktrees_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || prune_worktrees(&PathBuf::from(repo_path)).map_err(|e| e.to_string()))
        .await
}

#[tauri::command]
async fn get_branch_stacks_cmd(repo_path: String) -> Result<Vec<StackBranchNode>, String> {
    run_blocking(move || {
        detect_branch_stacks(&PathBuf::from(repo_path))
            .map(|(s, _)| s)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn set_stack_parent_cmd(
    repo_path: String,
    branch: String,
    parent_branch: Option<String>,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        set_stack_parent(
            &PathBuf::from(repo_path),
            &branch,
            parent_branch.as_deref(),
        )
        .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn restack_cascade_cmd(
    repo_path: String,
    root_branch: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let path = PathBuf::from(repo_path);
        let _ = capture_snapshot(&path, &format!("Before Restack Cascade from {root_branch}"));
        restack_cascade(&path, &root_branch).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn list_submodules_cmd(repo_path: String) -> Result<Vec<SubmoduleInfo>, String> {
    run_blocking(move || {
        list_submodules(&PathBuf::from(repo_path))
            .map(|(s, _)| s)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn update_submodules_cmd(
    repo_path: String,
    init: bool,
    recursive: bool,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        update_submodules(&PathBuf::from(repo_path), init, recursive).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn inspect_lfs_cmd(repo_path: String) -> Result<LfsStatusInfo, String> {
    run_blocking(move || {
        inspect_lfs(&PathBuf::from(repo_path))
            .map(|(l, _)| l)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn lfs_pull_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || lfs_pull(&PathBuf::from(repo_path)).map_err(|e| e.to_string())).await
}

#[tauri::command]
async fn get_image_diff_cmd(
    repo_path: String,
    file_path: String,
    staged: bool,
) -> Result<ImageDiffData, String> {
    run_blocking(move || {
        read_image_diff_data(&PathBuf::from(repo_path), &file_path, staged)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn open_external_cmd(path: String, mode: String) -> Result<String, String> {
    run_blocking(move || open_external_app(&PathBuf::from(path), &mode).map_err(|e| e.to_string()))
        .await
}

// ============================================================================
// Phase 6 Commands: Bisect, Archaeology, Bloat Radar, Forge Bridge & Exposé
// ============================================================================

#[tauri::command]
async fn get_bisect_state_cmd(repo_path: String) -> Result<BisectState, String> {
    run_blocking(move || {
        get_bisect_state(&PathBuf::from(repo_path))
            .map(|(b, _)| b)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn bisect_start_cmd(
    repo_path: String,
    bad_ref: String,
    good_ref: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        bisect_start(&PathBuf::from(repo_path), &bad_ref, &good_ref).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn bisect_mark_cmd(repo_path: String, verdict: String) -> Result<MutationResult, String> {
    run_blocking(move || {
        bisect_mark(&PathBuf::from(repo_path), &verdict).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn bisect_reset_cmd(repo_path: String) -> Result<MutationResult, String> {
    run_blocking(move || bisect_reset(&PathBuf::from(repo_path)).map_err(|e| e.to_string())).await
}

#[tauri::command]
async fn file_history_cmd(
    repo_path: String,
    file_path: String,
    limit: Option<usize>,
) -> Result<Vec<FileHistoryEntry>, String> {
    run_blocking(move || {
        file_history(&PathBuf::from(repo_path), &file_path, limit.unwrap_or(50))
            .map(|(h, _)| h)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn read_file_at_commit_cmd(
    repo_path: String,
    oid: String,
    file_path: String,
) -> Result<String, String> {
    run_blocking(move || {
        read_file_at_commit(&PathBuf::from(repo_path), &oid, &file_path)
            .map(|(txt, _)| txt)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn blame_file_cmd(repo_path: String, file_path: String) -> Result<Vec<BlameLine>, String> {
    run_blocking(move || {
        blame_file(&PathBuf::from(repo_path), &file_path)
            .map(|(b, _)| b)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn pickaxe_search_cmd(
    repo_path: String,
    query: String,
    is_regex: bool,
) -> Result<Vec<PickaxeHit>, String> {
    run_blocking(move || {
        pickaxe_search(&PathBuf::from(repo_path), &query, is_regex)
            .map(|(p, _)| p)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn debug_gitignore_cmd(
    repo_path: String,
    file_path: String,
) -> Result<IgnoreRuleMatch, String> {
    run_blocking(move || {
        debug_gitignore(&PathBuf::from(repo_path), &file_path)
            .map(|(m, _)| m)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn analyze_repo_bloat_cmd(
    repo_path: String,
    limit: Option<usize>,
) -> Result<Vec<BloatObject>, String> {
    run_blocking(move || {
        analyze_repo_bloat(&PathBuf::from(repo_path), limit.unwrap_or(20))
            .map(|(b, _)| b)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn fetch_forge_prs_cmd(repo_path: String) -> Result<Vec<ForgePullRequest>, String> {
    run_blocking(move || {
        fetch_forge_prs(&PathBuf::from(repo_path))
            .map(|(prs, _)| prs)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn batch_fetch_repos_cmd(repo_paths: Vec<String>) -> Result<Vec<BatchFetchEntry>, String> {
    run_blocking(move || {
        Ok(batch_fetch_repos(&repo_paths)
            .into_iter()
            .map(|(repo_path, ok, message)| BatchFetchEntry {
                repo_path,
                ok,
                message,
            })
            .collect())
    })
    .await
}

fn settings_file_path() -> PathBuf {
    #[cfg(windows)]
    if let Ok(appdata) = std::env::var("APPDATA") {
        if !appdata.trim().is_empty() {
            return PathBuf::from(appdata).join("gCosmos").join("settings.json");
        }
    }
    if let Ok(home) = std::env::var("HOME").or_else(|_| std::env::var("USERPROFILE")) {
        if !home.trim().is_empty() {
            return PathBuf::from(home)
                .join(".config")
                .join("gcosmos")
                .join("settings.json");
        }
    }
    std::env::temp_dir().join("gcosmos-settings.json")
}

fn load_app_settings_from_disk() -> AppSettings {
    let path = settings_file_path();
    let Ok(raw) = std::fs::read_to_string(path) else {
        return AppSettings::default().normalized();
    };
    AppSettings::from_json_lenient(&raw)
}

fn save_app_settings_to_disk(settings: &AppSettings) -> Result<(), String> {
    let path = settings_file_path();
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let normalized = settings.clone().normalized();
    let json = serde_json::to_string_pretty(&normalized).map_err(|e| e.to_string())?;
    write_atomic(&path, json.as_bytes()).map_err(|e| e.to_string())
}

#[tauri::command]
fn settings_load() -> Result<AppSettings, String> {
    Ok(load_app_settings_from_disk())
}

#[tauri::command]
fn settings_save(settings: AppSettings) -> Result<(), String> {
    save_app_settings_to_disk(&settings)
}

#[tauri::command]
fn window_set_appearance(
    window: tauri::Window,
    app_opacity: f32,
    backdrop_effect: String,
) -> Result<(), String> {
    apply_native_window_appearance(&window, app_opacity, &backdrop_effect)
}

#[cfg(windows)]
fn apply_native_window_appearance(
    window: &tauri::Window,
    app_opacity: f32,
    backdrop_effect: &str,
) -> Result<(), String> {
    use std::ffi::c_void;
    use tauri::window::{Color, Effect, EffectState, EffectsBuilder};
    use windows::Win32::Foundation::{COLORREF, HWND};
    use windows::Win32::Graphics::Dwm::{
        DwmExtendFrameIntoClientArea, DwmSetWindowAttribute, DWMWA_USE_IMMERSIVE_DARK_MODE,
    };
    use windows::Win32::UI::Controls::MARGINS;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetWindowLongW, SetLayeredWindowAttributes, SetWindowLongW, GWL_EXSTYLE, LWA_ALPHA,
        WS_EX_LAYERED,
    };

    let raw_hwnd = window.hwnd().map_err(|e| e.to_string())?;
    let hwnd = HWND(raw_hwnd.0 as *mut c_void);
    let clamped_opacity = app_opacity.clamp(0.4, 1.0);

    let effects_cfg = match backdrop_effect {
        "acrylic" => Some(
            EffectsBuilder::new()
                .effect(Effect::Acrylic)
                .state(EffectState::Active)
                .color(Color(9, 13, 22, 28))
                .build(),
        ),
        "mica" => Some(
            EffectsBuilder::new()
                .effect(Effect::Mica)
                .state(EffectState::Active)
                .build(),
        ),
        "tabbed" => Some(
            EffectsBuilder::new()
                .effect(Effect::Tabbed)
                .state(EffectState::Active)
                .build(),
        ),
        _ => None,
    };

    let _ = window.set_effects(effects_cfg);

    unsafe {
        let dark_mode: i32 = 1;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_USE_IMMERSIVE_DARK_MODE,
            &dark_mode as *const i32 as *const c_void,
            std::mem::size_of::<i32>() as u32,
        );

        let glass_margins = MARGINS {
            cxLeftWidth: -1,
            cxRightWidth: -1,
            cyTopHeight: -1,
            cyBottomHeight: -1,
        };
        let _ = DwmExtendFrameIntoClientArea(hwnd, &glass_margins);

        let ex_style = GetWindowLongW(hwnd, GWL_EXSTYLE);
        if clamped_opacity < 0.995 && backdrop_effect == "none" {
            if (ex_style & (WS_EX_LAYERED.0 as i32)) == 0 {
                SetWindowLongW(hwnd, GWL_EXSTYLE, ex_style | (WS_EX_LAYERED.0 as i32));
            }
            let alpha = (clamped_opacity * 255.0).round().clamp(100.0, 255.0) as u8;
            let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), alpha, LWA_ALPHA);
        } else if (ex_style & (WS_EX_LAYERED.0 as i32)) != 0 {
            let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 255, LWA_ALPHA);
            SetWindowLongW(hwnd, GWL_EXSTYLE, ex_style & !(WS_EX_LAYERED.0 as i32));
        }
    }

    Ok(())
}

#[cfg(not(windows))]
fn apply_native_window_appearance(
    _window: &tauri::Window,
    _app_opacity: f32,
    _backdrop_effect: &str,
) -> Result<(), String> {
    Ok(())
}

#[tauri::command]
async fn read_git_config_cmd(
    repo_path: Option<String>,
    global: bool,
) -> Result<GitConfigSettings, String> {
    run_blocking(move || {
        let p = repo_path.map(PathBuf::from);
        read_git_config_settings(p.as_deref(), global)
            .map(|(cfg, _)| cfg)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn write_git_config_cmd(
    repo_path: Option<String>,
    global: bool,
    config: GitConfigSettings,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        let p = repo_path.map(PathBuf::from);
        write_git_config_settings(p.as_deref(), global, &config).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn get_pr_detail_cmd(repo_path: String, pr_number: u64) -> Result<PrDetail, String> {
    run_blocking(move || {
        get_pr_detail(&PathBuf::from(repo_path), pr_number)
            .map(|(detail, _)| detail)
            .map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn get_pr_file_diff_cmd(
    repo_path: String,
    pr_number: u64,
    file_path: String,
) -> Result<FileDiffResponse, String> {
    run_blocking(move || {
        let (diff, command_event) =
            get_pr_file_diff(&PathBuf::from(repo_path), pr_number, &file_path)
                .map_err(|e| e.to_string())?;
        Ok(FileDiffResponse {
            diff,
            command_event,
        })
    })
    .await
}

#[tauri::command]
async fn checkout_pr_cmd(
    repo_path: String,
    pr_number: u64,
    head_ref: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        checkout_pr(&PathBuf::from(repo_path), pr_number, &head_ref).map_err(|e| e.to_string())
    })
    .await
}

#[tauri::command]
async fn open_pr_worktree_cmd(
    repo_path: String,
    pr_number: u64,
    head_ref: String,
    worktree_path: String,
) -> Result<MutationResult, String> {
    run_blocking(move || {
        open_pr_worktree(
            &PathBuf::from(repo_path),
            pr_number,
            &head_ref,
            &PathBuf::from(worktree_path),
        )
        .map_err(|e| e.to_string())
    })
    .await
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let initial_settings = load_app_settings_from_disk();
    tauri::Builder::default()
        .manage(updater::UpdaterState::default())
        .setup(move |app| {
            if let Some(win) = app.get_webview_window("main") {
                let raw_win = win.as_ref().window();
                let _ = apply_native_window_appearance(
                    &raw_win,
                    1.0,
                    &initial_settings.backdrop_effect,
                );
            }
            let show_item = MenuItem::with_id(app, "show", "Show gCosmos Observatory", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "Quit gCosmos", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&show_item, &quit_item])?;

            if let Some(icon) = app.default_window_icon().cloned() {
                let _ = TrayIconBuilder::new()
                    .icon(icon)
                    .tooltip("Git Cosmos")
                    .menu(&menu)
                    .show_menu_on_left_click(false)
                    .on_menu_event(|app, event| match event.id.as_ref() {
                        "show" => {
                            if let Some(win) = app.get_webview_window("main") {
                                let _ = win.show();
                                let _ = win.unminimize();
                                let _ = win.set_focus();
                            }
                        }
                        "quit" => app.exit(0),
                        _ => {}
                    })
                    .on_tray_icon_event(|tray, event| {
                        if let TrayIconEvent::Click {
                            button: MouseButton::Left,
                            button_state: MouseButtonState::Up,
                            ..
                        } = event
                        {
                            if let Some(win) = tray.app_handle().get_webview_window("main") {
                                let _ = win.show();
                                let _ = win.unminimize();
                                let _ = win.set_focus();
                            }
                        }
                    })
                    .build(app);
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            run_git_doctor,
            open_repo_observatory,
            dry_run_merge,
            scan_workspace_repos,
            scan_workspace_folders,
            pick_folder_dialog,
            updater::updater_app_version,
            updater::updater_check,
            updater::updater_install_and_restart,
            get_working_file_diff,
            get_commit_detail,
            get_commit_file_diff,
            get_branch_net_summary,
            get_range_file_diff,
            stage_files_cmd,
            unstage_files_cmd,
            stage_all_cmd,
            stage_all_safe_cmd,
            unstage_all_cmd,
            discard_file_cmd,
            stage_hunk_cmd,
            stage_lines_cmd,
            commit_changes_cmd,
            checkout_branch_cmd,
            create_branch_cmd,
            delete_branch_cmd,
            merge_branch_cmd,
            cherry_pick_cmd,
            revert_commit_cmd,
            create_tag_cmd,
            delete_tag_cmd,
            fetch_cmd,
            pull_cmd,
            push_cmd,
            create_stash_cmd,
            apply_stash_cmd,
            drop_stash_cmd,
            clone_repo_cmd,
            init_repo_cmd,
            capture_snapshot_cmd,
            restore_snapshot_cmd,
            upsert_staging_lane_cmd,
            delete_staging_lane_cmd,
            assign_file_to_lane_cmd,
            commit_lane_cmd,
            get_conflict_file_cmd,
            resolve_conflict_file_cmd,
            resolve_conflict_side_cmd,
            continue_operation_cmd,
            abort_operation_cmd,
            get_rebase_plan_cmd,
            execute_rebase_plan_cmd,
            analyze_absorb_cmd,
            apply_absorb_cmd,
            list_worktrees_cmd,
            add_worktree_cmd,
            remove_worktree_cmd,
            prune_worktrees_cmd,
            get_branch_stacks_cmd,
            set_stack_parent_cmd,
            restack_cascade_cmd,
            list_submodules_cmd,
            update_submodules_cmd,
            inspect_lfs_cmd,
            lfs_pull_cmd,
            get_image_diff_cmd,
            open_external_cmd,
            get_bisect_state_cmd,
            bisect_start_cmd,
            bisect_mark_cmd,
            bisect_reset_cmd,
            file_history_cmd,
            read_file_at_commit_cmd,
            blame_file_cmd,
            pickaxe_search_cmd,
            debug_gitignore_cmd,
            analyze_repo_bloat_cmd,
            fetch_forge_prs_cmd,
            batch_fetch_repos_cmd,
            settings_load,
            settings_save,
            window_set_appearance,
            read_git_config_cmd,
            write_git_config_cmd,
            get_pr_detail_cmd,
            get_pr_file_diff_cmd,
            checkout_pr_cmd,
            open_pr_worktree_cmd,
        ])
        .run(tauri::generate_context!())
        .expect("error while running gCosmos desktop application");
}
