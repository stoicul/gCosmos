use std::path::PathBuf;
use std::time::Instant;

use chrono::Utc;
use gcosmos_core::{
    DoctorReport, DryRunPreview, GitCommandEvent, GraphLayout, RepoSummary, WorkingTreeFile,
};
use gcosmos_diagnostics::run_doctor;
use gcosmos_git_cli::dry_run_merge_tree;
use gcosmos_git_read::{
    read_commits, read_repo_summary, read_repo_summary_lightweight, read_working_tree_status,
};
use gcosmos_graph::layout_commits;
use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RepoObservatoryPayload {
    pub summary: RepoSummary,
    pub layout: GraphLayout,
    pub working_tree: Vec<WorkingTreeFile>,
    pub command_events: Vec<GitCommandEvent>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DryRunResponse {
    pub preview: DryRunPreview,
    pub command_event: GitCommandEvent,
}

#[tauri::command]
async fn run_git_doctor(repo_path: Option<String>) -> Result<DoctorReport, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let path_buf = repo_path.as_deref().map(PathBuf::from);
        run_doctor(path_buf.as_deref())
    })
    .await
    .map_err(|e| format!("Git Doctor task failed: {e}"))
}

#[tauri::command]
async fn open_repo_observatory(
    repo_path: String,
    commit_limit: Option<usize>,
) -> Result<RepoObservatoryPayload, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let path = PathBuf::from(&repo_path);
        let limit = commit_limit.unwrap_or(250).clamp(1, 5000);
        let started = Instant::now();

        let summary = read_repo_summary(&path).map_err(|e| e.to_string())?;
        let commits = read_commits(&path, limit).map_err(|e| e.to_string())?;
        let layout = layout_commits(&commits);
        let working_tree = read_working_tree_status(&path).map_err(|e| e.to_string())?;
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
                "Loaded {} commits ({} lanes), {} dirty files",
                layout.rows.len(),
                layout.max_lanes,
                working_tree.len()
            ),
            stderr_preview: String::new(),
            timestamp_utc: Utc::now().to_rfc3339(),
        }];

        Ok(RepoObservatoryPayload {
            summary,
            layout,
            working_tree,
            command_events,
        })
    })
    .await
    .map_err(|e| format!("Observatory load task failed: {e}"))?
}

#[tauri::command]
async fn dry_run_merge(
    repo_path: String,
    base_ref: String,
    head_ref: String,
) -> Result<DryRunResponse, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let path = PathBuf::from(repo_path);
        let (preview, command_event) =
            dry_run_merge_tree(&path, &base_ref, &head_ref).map_err(|e| e.to_string())?;
        Ok(DryRunResponse {
            preview,
            command_event,
        })
    })
    .await
    .map_err(|e| format!("Dry-run task failed: {e}"))?
}

#[tauri::command]
async fn scan_workspace_repos(root_path: String) -> Result<Vec<RepoSummary>, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let root = PathBuf::from(&root_path);
        if !root.exists() {
            return Err(format!("Folder does not exist: {root_path}"));
        }

        let mut repos = Vec::new();
        if root.join(".git").exists() {
            if let Ok(summary) = read_repo_summary_lightweight(&root) {
                repos.push(summary);
            }
        }

        if let Ok(entries) = std::fs::read_dir(&root) {
            for entry in entries.flatten().take(48) {
                let p = entry.path();
                if p.is_dir() && p.join(".git").exists() {
                    if let Ok(summary) = read_repo_summary_lightweight(&p) {
                        if !repos.iter().any(|r| r.root_path == summary.root_path) {
                            repos.push(summary);
                        }
                    }
                }
            }
        }

        repos.sort_by(|a, b| a.repo_name.to_lowercase().cmp(&b.repo_name.to_lowercase()));
        Ok(repos)
    })
    .await
    .map_err(|e| format!("Workspace scan task failed: {e}"))?
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            run_git_doctor,
            open_repo_observatory,
            dry_run_merge,
            scan_workspace_repos,
        ])
        .run(tauri::generate_context!())
        .expect("error while running gCosmos desktop application");
}
