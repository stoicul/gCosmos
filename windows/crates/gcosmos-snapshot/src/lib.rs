pub mod lanes;
pub mod time_machine;

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use gcosmos_git_cli::run_git;
use thiserror::Error;

static TEMP_FILE_SEQ: AtomicU64 = AtomicU64::new(1);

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
    let seq = TEMP_FILE_SEQ.fetch_add(1, Ordering::Relaxed);
    gcosmos_dir.join(format!("{prefix}-{nanos}-{seq}.index"))
}

/// Replaces a file in one step, so a crash or full disk never leaves it half written.
pub fn write_atomic(path: &Path, contents: &[u8]) -> std::io::Result<()> {
    let seq = TEMP_FILE_SEQ.fetch_add(1, Ordering::Relaxed);
    let temp = path.with_extension(format!("{}-{seq}.tmp", std::process::id()));
    let written = std::fs::write(&temp, contents).and_then(|()| std::fs::rename(&temp, path));
    if written.is_err() {
        let _ = std::fs::remove_file(&temp);
    }
    written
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

    #[test]
    fn restore_works_over_uncommitted_edits_and_keeps_them_recoverable() {
        let dir = make_temp_repo("tm_dirty");
        run_git(&dir, &["config", "core.autocrlf", "false"]).unwrap();
        fs::write(dir.join("app.txt"), "v1\n").unwrap();
        stage_files(&dir, &["app.txt".to_string()]).unwrap();
        create_commit(&dir, "v1", None, false).unwrap();
        let snap = capture_snapshot(&dir, "at v1").unwrap();

        fs::write(dir.join("app.txt"), "v2\n").unwrap();
        stage_files(&dir, &["app.txt".to_string()]).unwrap();
        create_commit(&dir, "v2", None, false).unwrap();
        fs::write(dir.join("app.txt"), "v2 plus unsaved work\n").unwrap();

        restore_snapshot(&dir, &snap.id).unwrap();
        assert_eq!(fs::read_to_string(dir.join("app.txt")).unwrap(), "v1\n");

        let safety = list_snapshots(&dir).unwrap().remove(0);
        restore_snapshot(&dir, &safety.id).unwrap();
        assert_eq!(
            fs::read_to_string(dir.join("app.txt")).unwrap(),
            "v2 plus unsaved work\n"
        );
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn committing_an_unchanged_bucket_explains_why_it_failed() {
        let dir = make_temp_repo("lane_empty");
        fs::write(dir.join("a.txt"), "a\n").unwrap();
        stage_files(&dir, &["a.txt".to_string()]).unwrap();
        create_commit(&dir, "base", None, false).unwrap();
        assign_file_to_lane(&dir, Some("lane-a"), "a.txt").unwrap();
        let err = commit_lane(&dir, "lane-a", "nothing", None).unwrap_err().to_string();
        assert!(err.contains("nothing to commit"), "{err}");
        let _ = fs::remove_dir_all(&dir);
    }
}
