pub mod lanes;
pub mod time_machine;

use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use chrono::Utc;
use gcosmos_core::GitCommandEvent;
use gcosmos_git_cli::{redact_arg, run_git};
use thiserror::Error;

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

static SNAP_EVENT_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Error)]
pub enum SnapshotError {
    #[error("git directory resolution failed: {0}")]
    GitDir(String),
    #[error("io failure: {0}")]
    Io(#[from] std::io::Error),
    #[error("serialization failure: {0}")]
    Serde(#[from] serde_json::Error),
    #[error("snapshot command failed: {0}")]
    Command(String),
    #[error("snapshot not found: {0}")]
    NotFound(String),
    #[error("invalid lane operation: {0}")]
    InvalidLane(String),
}

pub(crate) fn resolve_gcosmos_dir(repo_path: &Path) -> Result<PathBuf, SnapshotError> {
    let (out, _) = run_git(repo_path, &["rev-parse", "--git-dir"])
        .map_err(|e| SnapshotError::GitDir(e.to_string()))?;
    if !out.status.success() {
        return Err(SnapshotError::GitDir(
            String::from_utf8_lossy(&out.stderr).trim().to_string(),
        ));
    }
    let raw_dir = String::from_utf8_lossy(&out.stdout).trim().to_string();
    let git_dir = PathBuf::from(raw_dir);
    let resolved = if git_dir.is_absolute() {
        git_dir
    } else {
        repo_path.join(git_dir)
    };
    let gcosmos_dir = resolved.join("gcosmos");
    std::fs::create_dir_all(&gcosmos_dir)?;
    Ok(gcosmos_dir)
}

pub(crate) fn unique_temp_index(gcosmos_dir: &Path, prefix: &str) -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let seq = SNAP_EVENT_ID.fetch_add(1, Ordering::Relaxed);
    gcosmos_dir.join(format!("{prefix}-{nanos}-{seq}.index"))
}

pub(crate) fn run_git_with_env(
    cwd: &Path,
    args: &[&str],
    index_file: Option<&Path>,
    stdin_bytes: Option<&[u8]>,
) -> Result<(Output, GitCommandEvent), SnapshotError> {
    let started = Instant::now();
    let mut cmd = Command::new("git");
    cmd.args(args)
        .current_dir(cwd)
        .env("GIT_TERMINAL_PROMPT", "0")
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    if let Some(idx) = index_file {
        cmd.env("GIT_INDEX_FILE", idx);
    }
    if stdin_bytes.is_some() {
        cmd.stdin(Stdio::piped());
    } else {
        cmd.stdin(Stdio::null());
    }

    #[cfg(windows)]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let mut child = cmd
        .spawn()
        .map_err(|e| SnapshotError::Command(e.to_string()))?;

    if let Some(bytes) = stdin_bytes {
        if let Some(mut stdin) = child.stdin.take() {
            let _ = stdin.write_all(bytes);
        }
    }

    let output = child
        .wait_with_output()
        .map_err(|e| SnapshotError::Command(e.to_string()))?;
    let duration_ms = started.elapsed().as_millis() as u64;
    let exit_code = output.status.code().unwrap_or(-1);
    let seq = SNAP_EVENT_ID.fetch_add(1, Ordering::Relaxed);

    let event = GitCommandEvent {
        id: format!("snap-{seq}"),
        program: "git".to_string(),
        args_redacted: args.iter().map(|a| redact_arg(a)).collect(),
        cwd: cwd.display().to_string(),
        duration_ms,
        exit_code,
        stdout_preview: String::from_utf8_lossy(&output.stdout)
            .trim()
            .chars()
            .take(300)
            .collect(),
        stderr_preview: String::from_utf8_lossy(&output.stderr)
            .trim()
            .chars()
            .take(300)
            .collect(),
        timestamp_utc: Utc::now().to_rfc3339(),
    };

    Ok((output, event))
}

#[cfg(test)]
mod tests {
    use super::lanes::{assign_file_to_lane, commit_lane, load_lanes};
    use super::time_machine::{capture_snapshot, list_snapshots, restore_snapshot};
    use gcosmos_git_cli::{create_commit, discard_file, run_git, stage_files};
    use std::fs;
    use std::path::PathBuf;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_temp_repo(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("gcosmos_snap_test_{name}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        run_git(&dir, &["init", "-b", "main"]).unwrap();
        run_git(&dir, &["config", "user.name", "Cosmos Tester"]).unwrap();
        run_git(&dir, &["config", "user.email", "tester@cosmos.dev"]).unwrap();
        dir
    }

    #[test]
    fn time_machine_captures_and_restores_discarded_uncommitted_edits() {
        let dir = make_temp_repo("tm_restore");
        fs::write(dir.join("app.txt"), "v1\n").unwrap();
        stage_files(&dir, &["app.txt".to_string()]).unwrap();
        create_commit(&dir, "base commit", None, false).unwrap();

        // Make an uncommitted edit and an untracked file
        fs::write(dir.join("app.txt"), "v1 + precious uncommitted edit\n").unwrap();
        fs::write(dir.join("notes.tmp"), "important note\n").unwrap();

        let snap = capture_snapshot(&dir, "Before discard").unwrap();
        assert!(snap.worktree_tree_oid.is_some());
        assert_eq!(snap.dirty_count, 2);

        // Discard app.txt and remove notes.tmp
        discard_file(&dir, "app.txt", false).unwrap();
        discard_file(&dir, "notes.tmp", true).unwrap();
        assert_eq!(
            fs::read_to_string(dir.join("app.txt"))
                .unwrap()
                .replace("\r\n", "\n"),
            "v1\n"
        );
        assert!(!dir.join("notes.tmp").exists());

        // Restore via Time Machine!
        restore_snapshot(&dir, &snap.id).unwrap();
        assert_eq!(
            fs::read_to_string(dir.join("app.txt"))
                .unwrap()
                .replace("\r\n", "\n"),
            "v1 + precious uncommitted edit\n"
        );
        assert_eq!(
            fs::read_to_string(dir.join("notes.tmp"))
                .unwrap()
                .replace("\r\n", "\n"),
            "important note\n"
        );

        let all = list_snapshots(&dir).unwrap();
        assert!(all.len() >= 2);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn smart_staging_lanes_commit_bucket_atomically_while_protecting_other_lanes() {
        let dir = make_temp_repo("smart_lanes");
        fs::write(dir.join("a.txt"), "a0\n").unwrap();
        fs::write(dir.join("b.txt"), "b0\n").unwrap();
        stage_files(&dir, &["a.txt".to_string(), "b.txt".to_string()]).unwrap();
        create_commit(&dir, "initial", None, false).unwrap();

        // Edit a.txt (Bucket A), b.txt (unassigned/other), and debug.log (Quarantine)
        fs::write(dir.join("a.txt"), "a1 feature\n").unwrap();
        fs::write(dir.join("b.txt"), "b1 separate work\n").unwrap();
        fs::write(dir.join("debug.log"), "console.log('keep local')\n").unwrap();

        assign_file_to_lane(&dir, Some("lane-a"), "a.txt").unwrap();
        assign_file_to_lane(&dir, Some("quarantine"), "debug.log").unwrap();

        let res = commit_lane(&dir, "lane-a", "feat: commit bucket A only", None).unwrap();
        assert!(res.ok);

        // Verify HEAD commit touched ONLY a.txt
        let (show_out, _) = run_git(&dir, &["show", "--name-only", "--format=", "HEAD"]).unwrap();
        let committed_files: Vec<String> = String::from_utf8_lossy(&show_out.stdout)
            .lines()
            .map(|l| l.trim().to_string())
            .filter(|l| !l.is_empty())
            .collect();
        assert_eq!(committed_files, vec!["a.txt".to_string()]);

        // Verify b.txt and debug.log remain dirty/untracked in working tree
        let (status_out, _) = run_git(&dir, &["status", "--porcelain"]).unwrap();
        let status_text = String::from_utf8_lossy(&status_out.stdout);
        assert!(status_text.contains("b.txt"));
        assert!(status_text.contains("debug.log"));
        assert!(!status_text.contains("a.txt"));

        // Verify lane-a files cleared while quarantine keeps debug.log
        let lanes = load_lanes(&dir).unwrap();
        let lane_a = lanes.iter().find(|l| l.id == "lane-a").unwrap();
        let quarantine = lanes.iter().find(|l| l.id == "quarantine").unwrap();
        assert!(lane_a.files.is_empty());
        assert_eq!(quarantine.files, vec!["debug.log".to_string()]);

        let _ = fs::remove_dir_all(&dir);
    }
}
