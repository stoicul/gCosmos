use std::collections::HashMap;
use std::path::Path;

use gcosmos_core::{BranchRef, CommitNode, FileStatusKind, RepoSummary, TagRef, WorkingTreeFile};
use gix::bstr::ByteSlice;
use gix::prelude::ObjectIdExt;
use gix::revision::walk::Sorting;
use gix::status::UntrackedFiles;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum GitReadError {
    #[error("failed to discover git repository at `{path}`: {message}")]
    Discover { path: String, message: String },
    #[error("git read failure: {0}")]
    Gix(String),
}

pub fn discover_repo(path: &Path) -> Result<gix::Repository, GitReadError> {
    let mut repo = gix::discover(path).map_err(|e| GitReadError::Discover {
        path: path.display().to_string(),
        message: e.to_string(),
    })?;
    // Speed up repeated commit lookups during rev-walks.
    repo.object_cache_size_if_unset(4 * 1024 * 1024);
    Ok(repo)
}

/// Local branches, remote branches, tags and the ref labels of each commit.
type CollectedRefs = (
    Vec<BranchRef>,
    Vec<BranchRef>,
    Vec<TagRef>,
    HashMap<String, Vec<String>>,
);

fn collect_refs(
    repo: &gix::Repository,
    head_full_name: Option<&str>,
) -> Result<CollectedRefs, GitReadError> {
    let mut local_branches = Vec::new();
    let mut remote_branches = Vec::new();
    let mut tags = Vec::new();
    let mut oid_labels: HashMap<String, Vec<String>> = HashMap::new();

    let platform = repo
        .references()
        .map_err(|e| GitReadError::Gix(e.to_string()))?;

    let iter = platform
        .all()
        .map_err(|e| GitReadError::Gix(e.to_string()))?;

    for reference_res in iter {
        let mut reference = match reference_res {
            Ok(r) => r,
            Err(_) => continue,
        };
        let full_name = reference.name().as_bstr().to_str_lossy().to_string();
        let target_id_obj = match reference.peel_to_id() {
            Ok(id) => Some(id),
            Err(_) => reference.try_id(),
        };
        let Some(id_obj) = target_id_obj else {
            continue;
        };
        let target_oid = id_obj.to_string();
        let last_commit_epoch = if full_name.starts_with("refs/heads/") {
            id_obj
                .object()
                .ok()
                .and_then(|o| o.try_into_commit().ok())
                .and_then(|c| c.time().ok())
                .map(|t| t.seconds)
                .unwrap_or(0)
        } else {
            0
        };

        if let Some(short) = full_name.strip_prefix("refs/heads/") {
            let is_head = head_full_name == Some(full_name.as_str());
            local_branches.push(BranchRef {
                name: short.to_string(),
                full_name: full_name.clone(),
                target_oid: target_oid.clone(),
                is_head,
                is_remote: false,
                last_commit_epoch,
            });
            oid_labels.entry(target_oid).or_default().push(short.to_string());
        } else if let Some(short) = full_name.strip_prefix("refs/remotes/") {
            if short.ends_with("/HEAD") {
                continue;
            }
            remote_branches.push(BranchRef {
                name: short.to_string(),
                full_name: full_name.clone(),
                target_oid: target_oid.clone(),
                is_head: false,
                is_remote: true,
                last_commit_epoch,
            });
            oid_labels.entry(target_oid).or_default().push(short.to_string());
        } else if let Some(short) = full_name.strip_prefix("refs/tags/") {
            tags.push(TagRef {
                name: short.to_string(),
                target_oid: target_oid.clone(),
            });
            oid_labels
                .entry(target_oid)
                .or_default()
                .push(format!("tag:{short}"));
        }
    }

    local_branches.sort_by(|a, b| b.is_head.cmp(&a.is_head).then(a.name.cmp(&b.name)));
    remote_branches.sort_by(|a, b| a.name.cmp(&b.name));
    tags.sort_by(|a, b| a.name.cmp(&b.name));

    Ok((local_branches, remote_branches, tags, oid_labels))
}

pub fn read_working_tree_status(path: &Path) -> Result<Vec<WorkingTreeFile>, GitReadError> {
    let repo = discover_repo(path)?;
    read_working_tree_status_repo(&repo)
}

fn read_working_tree_status_repo(repo: &gix::Repository) -> Result<Vec<WorkingTreeFile>, GitReadError> {
    if repo.is_bare() {
        return Ok(Vec::new());
    }

    let iter = repo
        .status(gix::progress::Discard)
        .map_err(|e| GitReadError::Gix(e.to_string()))?
        .untracked_files(UntrackedFiles::Collapsed)
        .index_worktree_submodules(None)
        .into_iter(Vec::new())
        .map_err(|e| GitReadError::Gix(e.to_string()))?;

    let mut files = Vec::new();
    for item_res in iter {
        let item = match item_res {
            Ok(i) => i,
            Err(_) => continue,
        };
        match item {
            gix::status::Item::IndexWorktree(iw_item) => {
                use gix::status::index_worktree::iter::Summary;
                let Some(summary) = iw_item.summary() else {
                    continue;
                };
                let status = match summary {
                    Summary::Added | Summary::IntentToAdd => FileStatusKind::Untracked,
                    Summary::Modified | Summary::TypeChange => FileStatusKind::Modified,
                    Summary::Removed => FileStatusKind::Deleted,
                    Summary::Renamed | Summary::Copied => FileStatusKind::Renamed,
                    Summary::Conflict => FileStatusKind::Conflicted,
                };
                files.push(WorkingTreeFile {
                    path: iw_item.rela_path().to_str_lossy().to_string(),
                    status,
                    staged: false,
                });
            }
            gix::status::Item::TreeIndex(change) => {
                use gix::diff::index::ChangeRef;
                let (path_bstr, status) = match &change {
                    ChangeRef::Addition { location, .. } => (location, FileStatusKind::Added),
                    ChangeRef::Deletion { location, .. } => (location, FileStatusKind::Deleted),
                    ChangeRef::Modification { location, .. } => (location, FileStatusKind::Modified),
                    ChangeRef::Rewrite { location, .. } => (location, FileStatusKind::Renamed),
                };
                files.push(WorkingTreeFile {
                    path: path_bstr.to_str_lossy().to_string(),
                    status,
                    staged: true,
                });
            }
        }
    }

    files.sort_by(|a, b| a.staged.cmp(&b.staged).reverse().then(a.path.cmp(&b.path)));
    Ok(files)
}

pub fn read_repo_summary(path: &Path) -> Result<RepoSummary, GitReadError> {
    read_repo_summary_inner(path, true)
}

/// Fast repository metadata scan without running a working-tree directory walk.
/// Ideal for scanning multi-repo workspace directories in milliseconds.
pub fn read_repo_summary_lightweight(path: &Path) -> Result<RepoSummary, GitReadError> {
    read_repo_summary_inner(path, false)
}

fn read_repo_summary_inner(path: &Path, include_status: bool) -> Result<RepoSummary, GitReadError> {
    let repo = discover_repo(path)?;
    let root_path = repo
        .workdir()
        .unwrap_or_else(|| repo.git_dir())
        .display()
        .to_string();
    let git_dir = repo.git_dir().display().to_string();
    let repo_name = Path::new(&root_path)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("repository")
        .to_string();

    let mut head = repo.head().map_err(|e| GitReadError::Gix(e.to_string()))?;
    let head_full_name = head
        .referent_name()
        .map(|n| n.as_bstr().to_str_lossy().to_string());
    let head_ref = head_full_name
        .as_deref()
        .map(|full| full.strip_prefix("refs/heads/").unwrap_or(full).to_string());
    let is_detached = head.is_detached();
    let head_oid = head.try_peel_to_id().ok().flatten().map(|id| id.to_string());

    let (local_branches, remote_branches, tags, _) =
        collect_refs(&repo, head_full_name.as_deref())?;

    let mut remotes: Vec<String> = repo
        .remote_names()
        .into_iter()
        .map(|n| n.to_str_lossy().to_string())
        .collect();
    remotes.sort();

    let (mut dirty_count, mut untracked_count) = if include_status {
        let wt_files = read_working_tree_status_repo(&repo)?;
        let untracked = wt_files
            .iter()
            .filter(|f| f.status == FileStatusKind::Untracked)
            .count();
        (wt_files.len(), untracked)
    } else {
        (0, 0)
    };
    let has_index_lock = repo.git_dir().join("index.lock").exists();

    let mut last_activity_epoch: i64 = 0;
    // Skip bare `index` and `HEAD` to avoid stat noise from IDE/fsmonitor scans or clean checkouts.
    for rel in [
        "logs/HEAD",
        "MERGE_HEAD",
        "rebase-merge",
        "rebase-apply",
        "CHERRY_PICK_HEAD",
    ] {
        if let Ok(meta) = std::fs::metadata(repo.git_dir().join(rel)) {
            if let Ok(mod_t) = meta.modified() {
                if let Ok(dur) = mod_t.duration_since(std::time::UNIX_EPOCH) {
                    let ep = dur.as_secs() as i64;
                    if ep > last_activity_epoch {
                        last_activity_epoch = ep;
                    }
                }
            }
        }
    }
    for b in &local_branches {
        if b.last_commit_epoch > last_activity_epoch {
            last_activity_epoch = b.last_commit_epoch;
        }
    }

    // Inspect linked worktree gitdirs under `.git/worktrees/*` so activity/edits in linked worktrees
    // also surface the repository in Live Mode during workspace scan.
    let wt_meta_root = repo.git_dir().join("worktrees");
    if let Ok(entries) = std::fs::read_dir(&wt_meta_root) {
        let recent_cutoff = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs() as i64 - 48 * 3600)
            .unwrap_or(0);
        for entry in entries.flatten().take(12) {
            let wt_meta = entry.path();
            for rel in [
                "logs/HEAD",
                "COMMIT_EDITMSG",
                "MERGE_HEAD",
                "rebase-merge",
                "rebase-apply",
                "CHERRY_PICK_HEAD",
            ] {
                if let Ok(meta) = std::fs::metadata(wt_meta.join(rel)) {
                    if let Ok(mod_t) = meta.modified() {
                        if let Ok(dur) = mod_t.duration_since(std::time::UNIX_EPOCH) {
                            let ep = dur.as_secs() as i64;
                            if ep > last_activity_epoch {
                                last_activity_epoch = ep;
                            }
                        }
                    }
                }
            }
            let idx_mod = std::fs::metadata(wt_meta.join("index"))
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0);
            let logs_mod = std::fs::metadata(wt_meta.join("logs/HEAD"))
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0);
            if idx_mod.max(logs_mod) >= recent_cutoff {
                if let Ok(gitdir_text) = std::fs::read_to_string(wt_meta.join("gitdir")) {
                    let dot_git = Path::new(gitdir_text.trim());
                    if let Some(wt_root) = dot_git.parent() {
                        if wt_root.exists() {
                            if let Ok(wt_repo) = discover_repo(wt_root) {
                                if let Ok(wt_files) = read_working_tree_status_repo(&wt_repo) {
                                    let wt_untracked = wt_files
                                        .iter()
                                        .filter(|f| f.status == FileStatusKind::Untracked)
                                        .count();
                                    dirty_count += wt_files.len();
                                    untracked_count += wt_untracked;
                                    for f in wt_files.iter().take(25) {
                                        if let Ok(meta) = std::fs::metadata(wt_root.join(&f.path)) {
                                            if let Ok(mod_t) = meta.modified() {
                                                if let Ok(dur) = mod_t.duration_since(std::time::UNIX_EPOCH) {
                                                    let ep = dur.as_secs() as i64;
                                                    if ep > last_activity_epoch {
                                                        last_activity_epoch = ep;
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Ok(RepoSummary {
        root_path,
        git_dir,
        repo_name,
        head_ref,
        head_oid,
        is_detached,
        local_branches,
        remote_branches,
        tags,
        remotes,
        dirty_count,
        untracked_count,
        has_index_lock,
        last_activity_epoch,
    })
}

pub fn read_commits(path: &Path, limit: usize) -> Result<Vec<CommitNode>, GitReadError> {
    read_commits_scoped(path, limit, "all")
}

pub fn read_commits_scoped(
    path: &Path,
    limit: usize,
    scope: &str,
) -> Result<Vec<CommitNode>, GitReadError> {
    let repo = discover_repo(path)?;
    if limit == 0 {
        return Ok(Vec::new());
    }

    let mut head = repo.head().map_err(|e| GitReadError::Gix(e.to_string()))?;
    let head_full_name = head
        .referent_name()
        .map(|n| n.as_bstr().to_str_lossy().to_string());
    let head_id_opt = head.try_peel_to_id().ok().flatten().map(|id| id.detach());

    let (local_branches, remote_branches, _, mut oid_labels) =
        collect_refs(&repo, head_full_name.as_deref())?;

    // Collect tips according to scope ("current" | "local" | "all").
    let mut tips = Vec::new();
    if let Some(hid) = head_id_opt {
        tips.push(hid);
        oid_labels
            .entry(hid.to_string())
            .or_default()
            .insert(0, "HEAD".to_string());
    }
    if scope != "current" {
        let iter: Box<dyn Iterator<Item = &BranchRef>> = if scope == "local" {
            Box::new(local_branches.iter())
        } else {
            Box::new(local_branches.iter().chain(remote_branches.iter()))
        };
        for branch in iter {
            if let Ok(oid) = gix::ObjectId::from_hex(branch.target_oid.as_bytes()) {
                if !tips.contains(&oid) {
                    tips.push(oid);
                }
            }
        }
    }

    if tips.is_empty() {
        return Ok(Vec::new());
    }

    let walk = repo
        .rev_walk(tips)
        .sorting(Sorting::ByCommitTime(Default::default()))
        .all()
        .map_err(|e| GitReadError::Gix(e.to_string()))?;

    let mut commits = Vec::with_capacity(limit.min(1024));
    for info_res in walk.take(limit) {
        let info = info_res.map_err(|e| GitReadError::Gix(e.to_string()))?;
        let oid_str = info.id.to_string();
        let short_oid: String = oid_str.chars().take(7).collect();
        let parents: Vec<String> = info.parent_ids.iter().map(|p| p.to_string()).collect();

        let commit_obj = info
            .id
            .attach(&repo)
            .object()
            .map_err(|e| GitReadError::Gix(e.to_string()))?
            .into_commit();

        let author = commit_obj
            .author()
            .map_err(|e| GitReadError::Gix(e.to_string()))?;
        let author_name = author.name.to_str_lossy().to_string();
        let author_email = author.email.to_str_lossy().to_string();
        let timestamp_epoch = info
            .commit_time
            .unwrap_or_else(|| author.time().map(|t| t.seconds).unwrap_or(0));
        let summary = commit_obj
            .message_raw()
            .ok()
            .and_then(|msg| msg.lines().next().map(|l| l.to_str_lossy().to_string()))
            .unwrap_or_default();
        let refs = oid_labels.get(&oid_str).cloned().unwrap_or_default();

        commits.push(CommitNode {
            oid: oid_str,
            short_oid,
            parents,
            author_name,
            author_email,
            timestamp_epoch,
            summary,
            refs,
        });
    }

    Ok(commits)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::process::Command;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn run_git_test(cwd: &Path, args: &[&str]) {
        let out = Command::new("git").args(args).current_dir(cwd).output().unwrap();
        assert!(
            out.status.success(),
            "git {:?} failed: {}",
            args,
            String::from_utf8_lossy(&out.stderr)
        );
    }

    #[test]
    fn reads_summary_commits_and_working_tree_from_temp_repo() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("gcosmos_read_test_{nanos}"));
        fs::create_dir_all(&dir).unwrap();

        run_git_test(&dir, &["init", "-b", "main"]);
        run_git_test(&dir, &["config", "user.name", "Cosmos Tester"]);
        run_git_test(&dir, &["config", "user.email", "tester@cosmos.dev"]);

        fs::write(dir.join("README.md"), "# Test\n").unwrap();
        run_git_test(&dir, &["add", "README.md"]);
        run_git_test(&dir, &["commit", "-m", "initial commit"]);

        // Add one staged file and one untracked file
        fs::write(dir.join("staged.txt"), "staged\n").unwrap();
        run_git_test(&dir, &["add", "staged.txt"]);
        fs::write(dir.join("untracked.txt"), "untracked\n").unwrap();

        let summary = read_repo_summary(&dir).unwrap();
        assert_eq!(summary.head_ref.as_deref(), Some("main"));
        assert!(!summary.is_detached);
        assert_eq!(summary.local_branches.len(), 1);
        assert_eq!(summary.dirty_count, 2);
        assert_eq!(summary.untracked_count, 1);

        let commits = read_commits_scoped(&dir, 10, "current").unwrap();
        assert_eq!(commits.len(), 1);
        assert_eq!(commits[0].summary, "initial commit");
        assert!(commits[0].refs.iter().any(|r| r == "HEAD"));
        assert!(commits[0].refs.iter().any(|r| r == "main"));

        let wt = read_working_tree_status(&dir).unwrap();
        assert_eq!(wt.len(), 2);
        assert!(wt.iter().any(|f| f.path == "staged.txt" && f.staged));
        assert!(wt
            .iter()
            .any(|f| f.path == "untracked.txt" && !f.staged && f.status == FileStatusKind::Untracked));

        let _ = fs::remove_dir_all(&dir);
    }
}
