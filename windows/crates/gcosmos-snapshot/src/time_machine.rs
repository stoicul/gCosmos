use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use chrono::Utc;
use gcosmos_core::{MutationResult, SnapshotEntry};
use gcosmos_git_cli::run_git;

use crate::{resolve_gcosmos_dir, run_git_with_env, unique_temp_index, SnapshotError};

const MAX_SNAPSHOTS: usize = 100;

fn snapshots_log_path(repo_path: &Path) -> Result<std::path::PathBuf, SnapshotError> {
    Ok(resolve_gcosmos_dir(repo_path)?.join("time-machine.jsonl"))
}

pub fn list_snapshots(repo_path: &Path) -> Result<Vec<SnapshotEntry>, SnapshotError> {
    let log_path = snapshots_log_path(repo_path)?;
    if !log_path.exists() {
        return Ok(Vec::new());
    }
    let text = fs::read_to_string(&log_path)?;
    let mut items: Vec<SnapshotEntry> = text
        .lines()
        .filter(|l| !l.trim().is_empty())
        .filter_map(|l| serde_json::from_str::<SnapshotEntry>(l).ok())
        .collect();
    items.reverse();
    Ok(items)
}

pub fn capture_snapshot(
    repo_path: &Path,
    action_label: &str,
) -> Result<SnapshotEntry, SnapshotError> {
    let gcosmos_dir = resolve_gcosmos_dir(repo_path)?;
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let id = format!("snap-{nanos}");

    let head_ref = run_git(repo_path, &["symbolic-ref", "--short", "HEAD"])
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().to_string());

    let head_oid = run_git(repo_path, &["rev-parse", "--verify", "HEAD"])
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().to_string());

    let dirty_count = run_git(repo_path, &["status", "--porcelain"])
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).lines().count())
        .unwrap_or(0);

    // Capture full working tree + untracked state in an isolated temp index (never touches .git/index).
    let temp_index = unique_temp_index(&gcosmos_dir, "tmp-tm");
    let mut worktree_tree_oid: Option<String> = None;
    let mut snapshot_ref: Option<String> = None;

    if let Some(ref oid) = head_oid {
        let _ = run_git_with_env(repo_path, &["read-tree", oid], Some(&temp_index), None);
    }
    let _ = run_git_with_env(repo_path, &["add", "-A"], Some(&temp_index), None);

    if let Ok((tree_out, _)) =
        run_git_with_env(repo_path, &["write-tree"], Some(&temp_index), None)
    {
        if tree_out.status.success() {
            let tree_oid = String::from_utf8_lossy(&tree_out.stdout).trim().to_string();
            if !tree_oid.is_empty() {
                worktree_tree_oid = Some(tree_oid.clone());

                let msg = format!("gCosmos Time Machine: {action_label}");
                let mut ct_args = vec!["commit-tree", &tree_oid];
                if let Some(ref parent) = head_oid {
                    ct_args.push("-p");
                    ct_args.push(parent);
                }
                ct_args.push("-m");
                ct_args.push(&msg);

                if let Ok((ct_out, _)) = run_git_with_env(repo_path, &ct_args, None, None) {
                    if ct_out.status.success() {
                        let commit_oid = String::from_utf8_lossy(&ct_out.stdout).trim().to_string();
                        let ref_name = format!("refs/gcosmos/snapshots/{id}");
                        if let Ok((ref_out, _)) =
                            run_git(repo_path, &["update-ref", &ref_name, &commit_oid])
                        {
                            if ref_out.status.success() {
                                snapshot_ref = Some(ref_name);
                            }
                        }
                    }
                }
            }
        }
    }

    let _ = fs::remove_file(&temp_index);

    let entry = SnapshotEntry {
        id,
        timestamp_utc: Utc::now().to_rfc3339(),
        action_label: action_label.to_string(),
        head_ref,
        head_oid,
        worktree_tree_oid,
        snapshot_ref,
        dirty_count,
    };

    let log_path = gcosmos_dir.join("time-machine.jsonl");
    let mut existing = list_snapshots(repo_path).unwrap_or_default();
    existing.reverse(); // oldest first
    existing.push(entry.clone());
    if existing.len() > MAX_SNAPSHOTS {
        let drop_n = existing.len() - MAX_SNAPSHOTS;
        for old in existing.drain(..drop_n) {
            if let Some(ref_name) = old.snapshot_ref {
                let _ = run_git(repo_path, &["update-ref", "-d", &ref_name]);
            }
        }
    }

    let mut file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(&log_path)?;
    for item in &existing {
        let line = serde_json::to_string(item)?;
        writeln!(file, "{line}")?;
    }

    Ok(entry)
}

pub fn restore_snapshot(
    repo_path: &Path,
    snapshot_id: &str,
) -> Result<MutationResult, SnapshotError> {
    let snapshots = list_snapshots(repo_path)?;
    let entry = snapshots
        .into_iter()
        .find(|s| s.id == snapshot_id)
        .ok_or_else(|| SnapshotError::NotFound(snapshot_id.to_string()))?;

    // Safety net before restoring
    let _ = capture_snapshot(repo_path, &format!("Before restoring '{}'", entry.action_label));

    let mut last_event = None;
    if let Some(ref oid) = entry.head_oid {
        let (out, ev) = if let Some(ref branch) = entry.head_ref {
            run_git(repo_path, &["checkout", "-B", branch, oid])
                .map_err(|e| SnapshotError::Command(e.to_string()))?
        } else {
            run_git(repo_path, &["checkout", "--detach", oid])
                .map_err(|e| SnapshotError::Command(e.to_string()))?
        };
        if !out.status.success() {
            return Err(SnapshotError::Command(
                String::from_utf8_lossy(&out.stderr).trim().to_string(),
            ));
        }
        last_event = Some(ev);
    }

    if let Some(ref tree_oid) = entry.worktree_tree_oid {
        let (rt_out, rt_ev) = run_git(repo_path, &["read-tree", "--reset", "-u", tree_oid])
            .map_err(|e| SnapshotError::Command(e.to_string()))?;
        if !rt_out.status.success() {
            return Err(SnapshotError::Command(
                String::from_utf8_lossy(&rt_out.stderr).trim().to_string(),
            ));
        }
        last_event = Some(rt_ev);

        if let Some(ref oid) = entry.head_oid {
            let _ = run_git(repo_path, &["reset", "--mixed", oid]);
        }
    }

    let event = last_event.ok_or_else(|| {
        SnapshotError::Command("Snapshot contained no restorable HEAD or tree OID".to_string())
    })?;

    Ok(MutationResult {
        ok: true,
        summary: format!("Restored Time Machine snapshot: {}", entry.action_label),
        command_event: event,
    })
}
