use std::collections::HashSet;
use std::fs;
use std::path::Path;
use std::process::Output;

use gcosmos_core::{GitCommandEvent, MutationResult, StagingLane, StagingLaneKind};
use gcosmos_git_cli::{run_git, run_git_with_index};

use crate::time_machine::capture_snapshot;
use crate::{resolve_gcosmos_dir, unique_temp_index, write_atomic, SnapshotError};

fn lanes_file_path(repo_path: &Path) -> Result<std::path::PathBuf, SnapshotError> {
    Ok(resolve_gcosmos_dir(repo_path)?.join("lanes.json"))
}

fn default_lanes() -> Vec<StagingLane> {
    vec![
        StagingLane {
            id: "lane-a".to_string(),
            name: "Bucket A".to_string(),
            kind: StagingLaneKind::Bucket,
            color: "#FB923C".to_string(),
            draft_summary: String::new(),
            draft_body: String::new(),
            files: Vec::new(),
        },
        StagingLane {
            id: "quarantine".to_string(),
            name: "Keep Local (Quarantine)".to_string(),
            kind: StagingLaneKind::Quarantine,
            color: "#FBBF24".to_string(),
            draft_summary: String::new(),
            draft_body: String::new(),
            files: Vec::new(),
        },
    ]
}

pub fn load_lanes(repo_path: &Path) -> Result<Vec<StagingLane>, SnapshotError> {
    let path = lanes_file_path(repo_path)?;
    if !path.exists() {
        let defaults = default_lanes();
        save_lanes(repo_path, &defaults)?;
        return Ok(defaults);
    }
    let text = fs::read_to_string(&path)?;
    let mut lanes: Vec<StagingLane> = serde_json::from_str(&text).unwrap_or_else(|_| default_lanes());
    if !lanes.iter().any(|l| l.kind == StagingLaneKind::Quarantine) {
        lanes.push(default_lanes().remove(1));
    }
    Ok(lanes)
}

pub fn save_lanes(repo_path: &Path, lanes: &[StagingLane]) -> Result<(), SnapshotError> {
    let path = lanes_file_path(repo_path)?;
    let json = serde_json::to_string_pretty(lanes)?;
    write_atomic(&path, json.as_bytes())?;
    Ok(())
}

pub fn upsert_lane(
    repo_path: &Path,
    lane: StagingLane,
) -> Result<Vec<StagingLane>, SnapshotError> {
    let mut lanes = load_lanes(repo_path)?;
    if let Some(existing) = lanes.iter_mut().find(|l| l.id == lane.id) {
        *existing = lane;
    } else {
        // Insert new Commit Buckets before Quarantine so Quarantine stays anchored on the right.
        let pos = lanes
            .iter()
            .position(|l| l.kind == StagingLaneKind::Quarantine)
            .unwrap_or(lanes.len());
        lanes.insert(pos, lane);
    }
    save_lanes(repo_path, &lanes)?;
    Ok(lanes)
}

pub fn delete_lane(
    repo_path: &Path,
    lane_id: &str,
) -> Result<Vec<StagingLane>, SnapshotError> {
    let mut lanes = load_lanes(repo_path)?;
    if lanes
        .iter()
        .any(|l| l.id == lane_id && l.kind == StagingLaneKind::Quarantine)
    {
        return Err(SnapshotError::InvalidLane(
            "The Keep Local / Quarantine lane cannot be deleted".to_string(),
        ));
    }
    lanes.retain(|l| l.id != lane_id);
    save_lanes(repo_path, &lanes)?;
    Ok(lanes)
}

pub fn assign_file_to_lane(
    repo_path: &Path,
    lane_id: Option<&str>,
    file_path: &str,
) -> Result<Vec<StagingLane>, SnapshotError> {
    let mut lanes = load_lanes(repo_path)?;
    for lane in &mut lanes {
        lane.files.retain(|f| f != file_path);
    }
    if let Some(target_id) = lane_id {
        let target = lanes
            .iter_mut()
            .find(|l| l.id == target_id)
            .ok_or_else(|| SnapshotError::InvalidLane(format!("Unknown lane: {target_id}")))?;
        if !target.files.iter().any(|f| f == file_path) {
            target.files.push(file_path.to_string());
        }
    }
    save_lanes(repo_path, &lanes)?;
    Ok(lanes)
}

pub fn quarantined_files(repo_path: &Path) -> HashSet<String> {
    load_lanes(repo_path)
        .unwrap_or_default()
        .into_iter()
        .filter(|l| l.kind == StagingLaneKind::Quarantine)
        .flat_map(|l| l.files)
        .collect()
}

fn lane_git(
    repo_path: &Path,
    args: &[&str],
    index: &Path,
    stdin: Option<&[u8]>,
) -> Result<(Output, GitCommandEvent), SnapshotError> {
    run_git_with_index(repo_path, args, index, stdin).map_err(|e| SnapshotError::Command(e.to_string()))
}

/// Atomically commits ONLY the files belonging to `lane_id` using an isolated `GIT_INDEX_FILE`
/// so `.git/HEAD` remains 100% standard and other lanes / Quarantine files stay untouched.
pub fn commit_lane(
    repo_path: &Path,
    lane_id: &str,
    summary: &str,
    body: Option<&str>,
) -> Result<MutationResult, SnapshotError> {
    let mut lanes = load_lanes(repo_path)?;
    let lane_idx = lanes
        .iter()
        .position(|l| l.id == lane_id)
        .ok_or_else(|| SnapshotError::InvalidLane(format!("Lane not found: {lane_id}")))?;

    if lanes[lane_idx].kind == StagingLaneKind::Quarantine {
        return Err(SnapshotError::InvalidLane(
            "Quarantine lane files are shielded from committing".to_string(),
        ));
    }
    if lanes[lane_idx].files.is_empty() {
        return Err(SnapshotError::InvalidLane(
            "Assign at least one file to this bucket before committing".to_string(),
        ));
    }
    let summary_trimmed = summary.trim();
    if summary_trimmed.is_empty() {
        return Err(SnapshotError::InvalidLane(
            "Commit summary is required".to_string(),
        ));
    }

    let lane_name = lanes[lane_idx].name.clone();
    let lane_files = lanes[lane_idx].files.clone();
    let _ = capture_snapshot(repo_path, &format!("Before committing bucket '{lane_name}'"));

    let gcosmos_dir = resolve_gcosmos_dir(repo_path)?;
    let temp_index = unique_temp_index(&gcosmos_dir, "tmp-lane");

    if let Ok((head_out, _)) = run_git(repo_path, &["rev-parse", "--verify", "HEAD"]) {
        if head_out.status.success() {
            let head_oid = String::from_utf8_lossy(&head_out.stdout).trim().to_string();
            let (rt_out, _) =
                lane_git(repo_path, &["read-tree", &head_oid], &temp_index, None)?;
            if !rt_out.status.success() {
                let _ = fs::remove_file(&temp_index);
                return Err(SnapshotError::Command(
                    String::from_utf8_lossy(&rt_out.stderr).trim().to_string(),
                ));
            }
        }
    }

    let mut add_args = vec!["add", "-A", "--"];
    for f in &lane_files {
        add_args.push(f.as_str());
    }
    let (add_out, _) = lane_git(repo_path, &add_args, &temp_index, None)?;
    if !add_out.status.success() {
        let _ = fs::remove_file(&temp_index);
        return Err(SnapshotError::Command(
            String::from_utf8_lossy(&add_out.stderr).trim().to_string(),
        ));
    }

    let message = match body.map(str::trim).filter(|b| !b.is_empty()) {
        Some(b) => format!("{summary_trimmed}\n\n{b}\n"),
        None => format!("{summary_trimmed}\n"),
    };
    let (commit_out, commit_ev) = lane_git(
        repo_path,
        &["commit", "-F", "-"],
        &temp_index,
        Some(message.as_bytes()),
    )?;
    let _ = fs::remove_file(&temp_index);

    if !commit_out.status.success() {
        // "nothing to commit" is reported on stdout, hook failures on stderr.
        let stderr = String::from_utf8_lossy(&commit_out.stderr).trim().to_string();
        let stdout = String::from_utf8_lossy(&commit_out.stdout).trim().to_string();
        return Err(SnapshotError::Command(if stderr.is_empty() {
            stdout
        } else {
            stderr
        }));
    }

    // Sync real .git/index entries for ONLY the committed lane files without touching other lanes!
    let mut reset_args = vec!["reset", "--mixed", "HEAD", "--"];
    for f in &lane_files {
        reset_args.push(f.as_str());
    }
    let _ = run_git(repo_path, &reset_args);

    lanes[lane_idx].files.clear();
    lanes[lane_idx].draft_summary.clear();
    lanes[lane_idx].draft_body.clear();
    save_lanes(repo_path, &lanes)?;

    Ok(MutationResult {
        ok: true,
        summary: format!(
            "Committed {} file(s) from bucket '{}'",
            lane_files.len(),
            lane_name
        ),
        command_event: commit_ev,
    })
}
