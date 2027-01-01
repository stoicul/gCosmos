use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use gcosmos_core::{
    GitCommandEvent, ImageDiffData, LfsStatusInfo, MutationResult, StackBranchNode,
    SubmoduleInfo, WorktreeInfo,
};

use crate::{ensure_success, read_git_config_value, run_git, run_program_with_timeout, GitCliError};

// ============================================================================
// Worktree Orbit
// ============================================================================

fn fast_resolve_worktree_git_dir(wt_path: &Path) -> Option<PathBuf> {
    let dot_git = wt_path.join(".git");
    if dot_git.is_dir() {
        return Some(dot_git);
    }
    let raw = fs::read_to_string(&dot_git).ok()?;
    for line in raw.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("gitdir:") {
            let p = PathBuf::from(rest.trim());
            return Some(if p.is_absolute() { p } else { wt_path.join(p) });
        }
    }
    None
}

fn enrich_worktree_live_activity(wt: &mut WorktreeInfo) {
    let wt_path = Path::new(&wt.path);
    if !wt_path.exists() {
        return;
    }

    let mut newest: i64 = 0;

    if let Ok((log_out, _)) = run_git(wt_path, &["log", "-1", "--format=%ct", "HEAD"]) {
        if log_out.status.success() {
            if let Ok(ep) = String::from_utf8_lossy(&log_out.stdout).trim().parse::<i64>() {
                if ep > newest {
                    newest = ep;
                }
            }
        }
    }

    if let Some(git_dir) = fast_resolve_worktree_git_dir(wt_path) {
        // Skip bare `index` and `HEAD`: IDEs, fsmonitor, and branch switches touch them without code edits.
        for rel in [
            "logs/HEAD",
            "MERGE_HEAD",
            "rebase-merge",
            "rebase-apply",
            "CHERRY_PICK_HEAD",
        ] {
            if let Ok(meta) = fs::metadata(git_dir.join(rel)) {
                if let Ok(mod_time) = meta.modified() {
                    if let Ok(dur) = mod_time.duration_since(std::time::UNIX_EPOCH) {
                        let ep = dur.as_secs() as i64;
                        if ep > newest {
                            newest = ep;
                        }
                    }
                }
            }
        }
    }

    if let Ok((out, _)) = run_git(
        wt_path,
        &["status", "--porcelain=v1", "--untracked-files=normal"],
    ) {
        if out.status.success() {
            let text = String::from_utf8_lossy(&out.stdout);
            let lines: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
            wt.dirty_count = lines.len();
            for line in lines.into_iter().take(25) {
                if line.len() >= 4 {
                    let raw_path = line[3..].trim().trim_matches('"');
                    let rel_path = raw_path.rsplit(" -> ").next().unwrap_or(raw_path);
                    if let Ok(meta) = fs::metadata(wt_path.join(rel_path)) {
                        if let Ok(mod_time) = meta.modified() {
                            if let Ok(dur) = mod_time.duration_since(std::time::UNIX_EPOCH) {
                                let ep = dur.as_secs() as i64;
                                if ep > newest {
                                    newest = ep;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    wt.last_activity_epoch = newest;
}

pub fn list_worktrees(repo_path: &Path) -> Result<(Vec<WorktreeInfo>, GitCommandEvent), GitCliError> {
    let (out, ev) = run_git(repo_path, &["worktree", "list", "--porcelain"])?;
    if !out.status.success() {
        return Err(GitCliError::CommandFailed {
            command: "git worktree list".to_string(),
            exit_code: ev.exit_code,
            stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    let text = String::from_utf8_lossy(&out.stdout);
    let mut worktrees = Vec::new();
    let mut cur_path: Option<String> = None;
    let mut cur_head = String::new();
    let mut cur_branch: Option<String> = None;
    let mut cur_detached = false;
    let mut cur_prunable = false;

    let flush = |list: &mut Vec<WorktreeInfo>,
                 path: &mut Option<String>,
                 head: &mut String,
                 branch: &mut Option<String>,
                 detached: &mut bool,
                 prunable: &mut bool| {
        if let Some(p) = path.take() {
            let is_main = list.is_empty();
            list.push(WorktreeInfo {
                path: p,
                head_oid: std::mem::take(head),
                branch: branch.take(),
                is_main,
                is_detached: *detached,
                is_prunable: *prunable,
                dirty_count: 0,
                last_activity_epoch: 0,
            });
            *detached = false;
            *prunable = false;
        }
    };

    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            flush(
                &mut worktrees,
                &mut cur_path,
                &mut cur_head,
                &mut cur_branch,
                &mut cur_detached,
                &mut cur_prunable,
            );
        } else if let Some(p) = trimmed.strip_prefix("worktree ") {
            cur_path = Some(p.to_string());
        } else if let Some(h) = trimmed.strip_prefix("HEAD ") {
            cur_head = h.to_string();
        } else if let Some(b) = trimmed.strip_prefix("branch ") {
            cur_branch = Some(b.strip_prefix("refs/heads/").unwrap_or(b).to_string());
        } else if trimmed == "detached" {
            cur_detached = true;
        } else if trimmed.starts_with("prunable") {
            cur_prunable = true;
        }
    }
    flush(
        &mut worktrees,
        &mut cur_path,
        &mut cur_head,
        &mut cur_branch,
        &mut cur_detached,
        &mut cur_prunable,
    );

    // Each worktree needs two Git calls; run a few at a time so polling stays responsive.
    let shown = worktrees.len().min(20);
    for group in worktrees[..shown].chunks_mut(4) {
        std::thread::scope(|scope| {
            for wt in group {
                scope.spawn(|| enrich_worktree_live_activity(wt));
            }
        });
    }

    Ok((worktrees, ev))
}

pub fn add_worktree(
    repo_path: &Path,
    worktree_path: &Path,
    branch: &str,
    create_new: bool,
    start_point: Option<&str>,
) -> Result<MutationResult, GitCliError> {
    let wt_str = worktree_path.display().to_string();
    let mut args = vec!["worktree", "add"];
    if create_new {
        args.push("-b");
        args.push(branch);
        args.push(&wt_str);
        if let Some(sp) = start_point.map(str::trim).filter(|s| !s.is_empty()) {
            args.push(sp);
        }
    } else {
        args.push(&wt_str);
        args.push(branch);
    }
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, &format!("Added worktree at {wt_str}"))
}

pub fn remove_worktree(
    repo_path: &Path,
    worktree_path: &Path,
    force: bool,
) -> Result<MutationResult, GitCliError> {
    let wt_str = worktree_path.display().to_string();
    let args: Vec<&str> = if force {
        vec!["worktree", "remove", "--force", &wt_str]
    } else {
        vec!["worktree", "remove", &wt_str]
    };
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, &format!("Removed worktree {wt_str}"))
}

pub fn prune_worktrees(repo_path: &Path) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["worktree", "prune"])?;
    ensure_success(out, ev, "Pruned stale worktrees")
}

// ============================================================================
// Local Stacked Branches & Restack Cascade
// ============================================================================

pub fn set_stack_parent(
    repo_path: &Path,
    branch: &str,
    parent_branch: Option<&str>,
) -> Result<MutationResult, GitCliError> {
    let key = format!("branch.{branch}.gcosmos-parent");
    match parent_branch.map(str::trim).filter(|s| !s.is_empty()) {
        Some(parent) => {
            let (out, ev) = run_git(repo_path, &["config", "--local", &key, parent])?;
            ensure_success(out, ev, &format!("Linked {branch} -> parent {parent}"))
        }
        None => {
            let (out, ev) = run_git(repo_path, &["config", "--local", "--unset", &key])?;
            ensure_success(out, ev, &format!("Cleared stack parent for {branch}"))
        }
    }
}

pub fn detect_branch_stacks(
    repo_path: &Path,
) -> Result<(Vec<StackBranchNode>, GitCommandEvent), GitCliError> {
    let (out, ev) = run_git(
        repo_path,
        &[
            "for-each-ref",
            "--format=%(refname:short)%09%(HEAD)",
            "refs/heads",
        ],
    )?;
    if !out.status.success() {
        return Ok((Vec::new(), ev));
    }

    let mut branches: Vec<(String, bool)> = Vec::new();
    for line in String::from_utf8_lossy(&out.stdout).lines() {
        let mut cols = line.splitn(2, '\t');
        let Some(name) = cols.next() else { continue };
        let is_head = cols.next().unwrap_or("").trim() == "*";
        branches.push((name.trim().to_string(), is_head));
    }

    let trunk = branches
        .iter()
        .find(|(n, _)| n == "main" || n == "master")
        .map(|(n, _)| n.clone());

    let mut nodes = Vec::new();
    for (name, is_head) in &branches {
        let configured_parent =
            read_git_config_value(repo_path, &format!("branch.{name}.gcosmos-parent"));
        let parent_linked = configured_parent.is_some();
        let parent_branch = configured_parent.or_else(|| {
            trunk
                .as_ref()
                .filter(|t| *t != name)
                .cloned()
        });

        let ahead_of_parent = if let Some(ref p) = parent_branch {
            let range = format!("{p}..{name}");
            run_git(repo_path, &["rev-list", "--count", &range])
                .ok()
                .filter(|(o, _)| o.status.success())
                .and_then(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().parse().ok())
                .unwrap_or(0)
        } else {
            0
        };

        nodes.push(StackBranchNode {
            name: name.clone(),
            parent_branch,
            parent_linked,
            ahead_of_parent,
            is_head: *is_head,
        });
    }

    Ok((nodes, ev))
}

pub fn restack_cascade(
    repo_path: &Path,
    root_branch: &str,
) -> Result<MutationResult, GitCliError> {
    let (st_out, _) = run_git(repo_path, &["status", "--porcelain"])?;
    if !String::from_utf8_lossy(&st_out.stdout).trim().is_empty() {
        return Err(GitCliError::CommandFailed {
            command: "restack-cascade".to_string(),
            exit_code: 1,
            stderr: "Working tree has uncommitted changes. Commit or stash before restacking.".to_string(),
        });
    }

    let (nodes, ev) = detect_branch_stacks(repo_path)?;
    let mut by_parent: HashMap<String, Vec<String>> = HashMap::new();
    let mut original_tips: HashMap<String, String> = HashMap::new();
    // Only branches the user linked belong to a stack. Unlinked branches merely compare with the
    // trunk and must never have their history rewritten here.
    for n in &nodes {
        let tip_ref = format!("refs/heads/{}", n.name);
        if let Ok((tip, _)) = run_git(repo_path, &["rev-parse", "--verify", &tip_ref]) {
            let oid = String::from_utf8_lossy(&tip.stdout).trim().to_string();
            original_tips.insert(n.name.clone(), oid);
        }
        if let Some(p) = n.parent_branch.as_ref().filter(|_| n.parent_linked) {
            by_parent.entry(p.clone()).or_default().push(n.name.clone());
        }
    }

    let orig_branch = run_git(repo_path, &["symbolic-ref", "--short", "HEAD"])
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().to_string());

    if !by_parent.contains_key(root_branch) {
        return Err(GitCliError::CommandFailed {
            command: "restack-cascade".to_string(),
            exit_code: 1,
            stderr: format!(
                "No branch is linked to '{root_branch}' yet. Pick a parent for the branches you want to restack first."
            ),
        });
    }

    // BFS order from root_branch through all child stack branches.
    let mut queue = vec![root_branch.to_string()];
    let mut visited = HashSet::new();
    let mut rebased_count = 0usize;
    let mut last_ev = ev;

    while let Some(parent) = queue.first().cloned() {
        queue.remove(0);
        if !visited.insert(parent.clone()) {
            continue;
        }
        if let Some(children) = by_parent.get(&parent) {
            for child in children {
                // Replay only the child's own commits: after its parent was rewritten, the parent's
                // old commits are still part of the child and would be applied a second time.
                let old_parent = original_tips.get(&parent).filter(|tip| {
                    run_git(repo_path, &["merge-base", "--is-ancestor", tip, child])
                        .is_ok_and(|(o, _)| o.status.success())
                });
                let args: Vec<&str> = match old_parent {
                    Some(tip) => vec!["rebase", "--onto", &parent, tip, child],
                    None => vec!["rebase", &parent, child],
                };
                let (rb_out, rb_ev) = run_git(repo_path, &args)?;
                last_ev = rb_ev;
                if !rb_out.status.success() {
                    return ensure_success(
                        rb_out,
                        last_ev,
                        &format!("Restack {child} onto {parent}"),
                    );
                }
                rebased_count += 1;
                queue.push(child.clone());
            }
        }
    }

    if let Some(orig) = orig_branch {
        let _ = run_git(repo_path, &["checkout", &orig, "--"]);
    }

    Ok(MutationResult {
        ok: true,
        summary: format!("Restack cascade complete ({rebased_count} child branch(es) updated)"),
        command_event: last_ev,
    })
}

// ============================================================================
// Submodules & Git LFS
// ============================================================================

pub fn list_submodules(
    repo_path: &Path,
) -> Result<(Vec<SubmoduleInfo>, GitCommandEvent), GitCliError> {
    let (out, ev) = run_git(repo_path, &["submodule", "status"])?;
    if !out.status.success() {
        return Ok((Vec::new(), ev));
    }
    let items = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter(|l| !l.trim().is_empty())
        .filter_map(|line| {
            let prefix = line.chars().next()?;
            let status = match prefix {
                '-' => "uninitialized",
                '+' => "modified",
                'U' => "conflict",
                _ => "clean",
            }
            .to_string();
            let rest = line[1..].trim();
            let mut parts = rest.split_whitespace();
            let oid = parts.next()?.to_string();
            let path = parts.next()?.to_string();
            let describe = parts.collect::<Vec<_>>().join(" ");
            Some(SubmoduleInfo {
                path,
                oid,
                status,
                describe,
            })
        })
        .collect();
    Ok((items, ev))
}

pub fn update_submodules(
    repo_path: &Path,
    init: bool,
    recursive: bool,
) -> Result<MutationResult, GitCliError> {
    let mut args = vec!["submodule", "update"];
    if init {
        args.push("--init");
    }
    if recursive {
        args.push("--recursive");
    }
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, "Updated submodules")
}

pub fn inspect_lfs(repo_path: &Path) -> Result<(LfsStatusInfo, GitCommandEvent), GitCliError> {
    let timeout = std::time::Duration::from_secs(3);
    let ver = run_program_with_timeout("git", repo_path, &["lfs", "version"], timeout)
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().to_string());

    let Some(version) = ver else {
        let (_, ev) = run_git(repo_path, &["--version"])?;
        return Ok((
            LfsStatusInfo {
                installed: false,
                version: None,
                tracked_patterns: Vec::new(),
                tracked_files_count: 0,
            },
            ev,
        ));
    };

    let (track_out, ev) = run_git(repo_path, &["lfs", "track"])?;
    let tracked_patterns: Vec<String> = String::from_utf8_lossy(&track_out.stdout)
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with("Listing tracked"))
        .map(|l| l.to_string())
        .collect();

    let tracked_files_count = run_git(repo_path, &["lfs", "ls-files", "-n"])
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| {
            String::from_utf8_lossy(&o.stdout)
                .lines()
                .filter(|l| !l.trim().is_empty())
                .count()
        })
        .unwrap_or(0);

    Ok((
        LfsStatusInfo {
            installed: true,
            version: Some(version),
            tracked_patterns,
            tracked_files_count,
        },
        ev,
    ))
}

pub fn lfs_pull(repo_path: &Path) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["lfs", "pull"])?;
    ensure_success(out, ev, "Pulled Git LFS objects")
}

// ============================================================================
// Visual Image Diff & External Companion Launcher (tCosmos / Explorer)
// ============================================================================

fn base64_encode(bytes: &[u8]) -> String {
    const TABLE: &[u8; 64] =
        b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let triple = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((triple >> 18) & 0x3F) as usize] as char);
        out.push(TABLE[((triple >> 12) & 0x3F) as usize] as char);
        out.push(if chunk.len() > 1 {
            TABLE[((triple >> 6) & 0x3F) as usize] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            TABLE[(triple & 0x3F) as usize] as char
        } else {
            '='
        });
    }
    out
}

pub fn image_mime_for_path(file_path: &str) -> Option<&'static str> {
    let ext = Path::new(file_path)
        .extension()
        .and_then(|s| s.to_str())?
        .to_ascii_lowercase();
    match ext.as_str() {
        "png" => Some("image/png"),
        "jpg" | "jpeg" => Some("image/jpeg"),
        "gif" => Some("image/gif"),
        "webp" => Some("image/webp"),
        "svg" => Some("image/svg+xml"),
        "bmp" => Some("image/bmp"),
        "ico" => Some("image/x-icon"),
        _ => None,
    }
}

pub fn read_image_diff_data(
    repo_path: &Path,
    file_path: &str,
    staged: bool,
) -> Result<ImageDiffData, GitCliError> {
    let mime = image_mime_for_path(file_path).unwrap_or("application/octet-stream");
    let head_spec = format!("HEAD:{file_path}");
    let old_data_url = run_git(repo_path, &["show", &head_spec])
        .ok()
        .filter(|(o, _)| o.status.success() && !o.stdout.is_empty())
        .map(|(o, _)| format!("data:{mime};base64,{}", base64_encode(&o.stdout)));

    let new_bytes = if staged {
        let idx_spec = format!(":{file_path}");
        run_git(repo_path, &["show", &idx_spec])
            .ok()
            .filter(|(o, _)| o.status.success())
            .map(|(o, _)| o.stdout)
    } else {
        fs::read(repo_path.join(file_path)).ok()
    };

    let new_data_url = new_bytes
        .filter(|b| !b.is_empty())
        .map(|b| format!("data:{mime};base64,{}", base64_encode(&b)));

    Ok(ImageDiffData {
        path: file_path.to_string(),
        mime_type: mime.to_string(),
        old_data_url,
        new_data_url,
    })
}

pub fn open_external_app(path: &Path, mode: &str) -> Result<String, GitCliError> {
    let target = path.display().to_string();
    match mode {
        "url" => {
            if !(target.starts_with("https://") || target.starts_with("http://")) {
                return Err(GitCliError::CommandFailed {
                    command: "open url".to_string(),
                    exit_code: 1,
                    stderr: "Only http(s) URLs are allowed".to_string(),
                });
            }
            #[cfg(windows)]
            {
                Command::new("rundll32.exe")
                    .args(["url.dll,FileProtocolHandler", &target])
                    .spawn()
                    .map_err(|source| GitCliError::Spawn {
                        program: "rundll32.exe".to_string(),
                        source,
                    })?;
            }
            #[cfg(target_os = "macos")]
            {
                Command::new("open").arg(&target).spawn().map_err(|source| {
                    GitCliError::Spawn {
                        program: "open".to_string(),
                        source,
                    }
                })?;
            }
            #[cfg(all(unix, not(target_os = "macos")))]
            {
                Command::new("xdg-open")
                    .arg(&target)
                    .spawn()
                    .map_err(|source| GitCliError::Spawn {
                        program: "xdg-open".to_string(),
                        source,
                    })?;
            }
            Ok(format!("Opened {target} in browser"))
        }
        "explorer" => {
            #[cfg(windows)]
            {
                Command::new("explorer.exe").arg(&target).spawn().map_err(|source| {
                    GitCliError::Spawn {
                        program: "explorer.exe".to_string(),
                        source,
                    }
                })?;
            }
            Ok(format!("Opened {target} in Explorer"))
        }
        "powershell" => {
            #[cfg(windows)]
            {
                Command::new("powershell")
                    .args([
                        "-NoExit",
                        "-Command",
                        &format!("Set-Location '{}'", target.replace('\'', "''")),
                    ])
                    .spawn()
                    .map_err(|source| GitCliError::Spawn {
                        program: "powershell".to_string(),
                        source,
                    })?;
            }
            Ok(format!("Opened PowerShell at {target}"))
        }
        "tcosmos" => {
            let local_tcosmos = Path::new(r"D:\development\tCosmos\windows\target\release\tcosmos-desktop.exe");
            let launched = if local_tcosmos.exists() {
                Command::new(local_tcosmos).current_dir(path).spawn().is_ok()
            } else {
                false
            };
            if launched {
                Ok(format!("Launched tCosmos at {target}"))
            } else {
                // Graceful fallback to Windows Terminal (`wt -d <path>`) or PowerShell
                #[cfg(windows)]
                {
                    if Command::new("wt").args(["-d", &target]).spawn().is_err() {
                        let _ = Command::new("powershell").args(["-NoExit", "-Command", &format!("Set-Location '{}'", target.replace('\'', "''"))]).spawn();
                    }
                }
                Ok(format!("Opened terminal at {target}"))
            }
        }
        _ => {
            #[cfg(windows)]
            {
                if Command::new("wt").args(["-d", &target]).spawn().is_err() {
                    let _ = Command::new("powershell")
                        .args([
                            "-NoExit",
                            "-Command",
                            &format!("Set-Location '{}'", target.replace('\'', "''")),
                        ])
                        .spawn();
                }
            }
            Ok(format!("Opened terminal at {target}"))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{create_branch, create_commit, stage_files};
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_repo(name: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("gcosmos_p5_{name}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        run_git(&dir, &["init", "-b", "main"]).unwrap();
        run_git(&dir, &["config", "user.name", "Phase5 Tester"]).unwrap();
        run_git(&dir, &["config", "user.email", "p5@cosmos.dev"]).unwrap();
        dir
    }

    #[test]
    fn worktree_add_list_remove_and_image_diff_data() {
        let dir = make_repo("wt_img");
        fs::write(dir.join("logo.svg"), "<svg></svg>\n").unwrap();
        stage_files(&dir, &["logo.svg".to_string()]).unwrap();
        create_commit(&dir, "initial svg", None, false).unwrap();

        fs::write(dir.join("logo.svg"), "<svg><circle/></svg>\n").unwrap();
        let img = read_image_diff_data(&dir, "logo.svg", false).unwrap();
        assert_eq!(img.mime_type, "image/svg+xml");
        assert!(img.old_data_url.as_deref().unwrap().starts_with("data:image/svg+xml;base64,"));
        assert!(img.new_data_url.as_deref().unwrap().starts_with("data:image/svg+xml;base64,"));
        assert_ne!(img.old_data_url, img.new_data_url);

        let wt_dir = dir.parent().unwrap().join(format!("{}_wt", dir.file_name().unwrap().to_string_lossy()));
        add_worktree(&dir, &wt_dir, "feat/wt", true, None).unwrap();
        let (wts, _) = list_worktrees(&dir).unwrap();
        assert_eq!(wts.len(), 2);

        remove_worktree(&dir, &wt_dir, true).unwrap();
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn stacked_branches_detect_and_restack_cascade() {
        let dir = make_repo("stacks");
        fs::write(dir.join("base.txt"), "0\n").unwrap();
        stage_files(&dir, &["base.txt".to_string()]).unwrap();
        create_commit(&dir, "root", None, false).unwrap();

        create_branch(&dir, "feat/api", None, true).unwrap();
        fs::write(dir.join("api.txt"), "api v1\n").unwrap();
        stage_files(&dir, &["api.txt".to_string()]).unwrap();
        create_commit(&dir, "feat: api", None, false).unwrap();
        set_stack_parent(&dir, "feat/api", Some("main")).unwrap();

        // Never linked to anything, so restacking must leave it alone.
        create_branch(&dir, "experiment", Some("main"), false).unwrap();

        create_branch(&dir, "feat/ui", None, true).unwrap();
        fs::write(dir.join("ui.txt"), "ui v1\n").unwrap();
        stage_files(&dir, &["ui.txt".to_string()]).unwrap();
        create_commit(&dir, "feat: ui", None, false).unwrap();
        set_stack_parent(&dir, "feat/ui", Some("feat/api")).unwrap();

        // Advance feat/api with a new commit
        run_git(&dir, &["checkout", "feat/api"]).unwrap();
        fs::write(dir.join("api2.txt"), "api v2\n").unwrap();
        stage_files(&dir, &["api2.txt".to_string()]).unwrap();
        create_commit(&dir, "feat: api v2", None, false).unwrap();

        restack_cascade(&dir, "feat/api").unwrap();

        // Verify feat/ui now includes api2.txt!
        run_git(&dir, &["checkout", "feat/ui"]).unwrap();
        assert!(dir.join("api2.txt").exists());

        let (stacks, _) = detect_branch_stacks(&dir).unwrap();
        assert!(stacks.iter().any(|s| s.name == "feat/ui" && s.parent_branch.as_deref() == Some("feat/api")));

        // Advance the trunk and restack the whole chain.
        run_git(&dir, &["checkout", "main"]).unwrap();
        fs::write(dir.join("trunk.txt"), "t\n").unwrap();
        stage_files(&dir, &["trunk.txt".to_string()]).unwrap();
        create_commit(&dir, "trunk moves", None, false).unwrap();
        restack_cascade(&dir, "main").unwrap();

        let count = |range: &str| {
            let (o, _) = run_git(&dir, &["rev-list", "--count", range]).unwrap();
            String::from_utf8_lossy(&o.stdout).trim().to_string()
        };
        assert_eq!(count("main..feat/ui"), "3");
        assert_eq!(count("feat/api..feat/ui"), "1");
        assert_eq!(count("experiment..main"), "1");
        assert!(restack_cascade(&dir, "experiment").is_err());

        let _ = fs::remove_dir_all(&dir);
    }
}
