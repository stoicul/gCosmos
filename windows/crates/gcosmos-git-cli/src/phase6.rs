use std::collections::{BTreeMap, HashMap};
use std::path::Path;
use std::time::Duration;

use gcosmos_core::{
    BisectState, BlameLine, BloatObject, CommitChangedFile, FileDiff, FileHistoryEntry,
    ForgePullRequest, GitCommandEvent, GitConfigSettings, IgnoreRuleMatch, MutationResult,
    PickaxeHit, PrCheckItem, PrDetail,
};

use crate::{clean_output, ensure_success, run_git, run_program_with_timeout, GitCliError};

// ============================================================================
// Visual Bisect Detective
// ============================================================================

pub fn get_bisect_state(repo_path: &Path) -> Result<(BisectState, GitCommandEvent), GitCliError> {
    let (out, ev) = run_git(repo_path, &["bisect", "log"])?;
    if !out.status.success() {
        return Ok((
            BisectState {
                active: false,
                current_oid: None,
                log_lines: Vec::new(),
            },
            ev,
        ));
    }

    let current_oid = run_git(repo_path, &["rev-parse", "--short", "HEAD"])
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().to_string());

    let log_lines: Vec<String> = String::from_utf8_lossy(&out.stdout)
        .lines()
        .map(|l| l.trim().to_string())
        .filter(|l| !l.is_empty())
        .collect();

    Ok((
        BisectState {
            active: true,
            current_oid,
            log_lines,
        },
        ev,
    ))
}

pub fn bisect_start(
    repo_path: &Path,
    bad_ref: &str,
    good_ref: &str,
) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["bisect", "start", bad_ref, good_ref])?;
    ensure_success(out, ev, "Started git bisect")
}

pub fn bisect_mark(repo_path: &Path, verdict: &str) -> Result<MutationResult, GitCliError> {
    let cmd = match verdict {
        "good" => "good",
        "bad" => "bad",
        "skip" => "skip",
        other => {
            return Err(GitCliError::CommandFailed {
                command: format!("bisect {other}"),
                exit_code: 1,
                stderr: "Invalid bisect verdict (expected good, bad, or skip)".to_string(),
            })
        }
    };
    let (out, ev) = run_git(repo_path, &["bisect", cmd])?;
    ensure_success(out, ev, &format!("Marked bisect commit {cmd}"))
}

pub fn bisect_reset(repo_path: &Path) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["bisect", "reset"])?;
    ensure_success(out, ev, "Ended bisect session")
}

// ============================================================================
// Code Archaeology: File Time-Slider, Blame Heatmap, Pickaxe, .gitignore, Bloat
// ============================================================================

pub fn file_history(
    repo_path: &Path,
    file_path: &str,
    limit: usize,
) -> Result<(Vec<FileHistoryEntry>, GitCommandEvent), GitCliError> {
    let limit_arg = format!("-n{}", limit.clamp(1, 200));
    let (out, ev) = run_git(
        repo_path,
        &[
            "log",
            "--follow",
            &limit_arg,
            "--format=%H%x09%h%x09%an%x09%at%x09%s",
            "--",
            file_path,
        ],
    )?;
    if !out.status.success() {
        return Ok((Vec::new(), ev));
    }

    let entries = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter(|l| !l.trim().is_empty())
        .filter_map(|line| {
            let mut cols = line.splitn(5, '\t');
            Some(FileHistoryEntry {
                oid: cols.next()?.trim().to_string(),
                short_oid: cols.next()?.trim().to_string(),
                author: cols.next()?.trim().to_string(),
                timestamp_epoch: cols.next()?.trim().parse().unwrap_or(0),
                summary: cols.next().unwrap_or("").trim().to_string(),
            })
        })
        .collect();

    Ok((entries, ev))
}

pub fn read_file_at_commit(
    repo_path: &Path,
    oid: &str,
    file_path: &str,
) -> Result<(String, GitCommandEvent), GitCliError> {
    let spec = format!("{oid}:{file_path}");
    let (out, ev) = run_git(repo_path, &["show", &spec])?;
    if !out.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git show {spec}"),
            exit_code: ev.exit_code,
            stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }
    Ok((String::from_utf8_lossy(&out.stdout).to_string(), ev))
}

pub fn blame_file(
    repo_path: &Path,
    file_path: &str,
) -> Result<(Vec<BlameLine>, GitCommandEvent), GitCliError> {
    let (out, ev) = run_git(repo_path, &["blame", "--line-porcelain", "HEAD", "--", file_path])?;
    if !out.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git blame {file_path}"),
            exit_code: ev.exit_code,
            stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    let text = String::from_utf8_lossy(&out.stdout);
    let mut lines = Vec::new();
    let mut cur_oid = String::new();
    let mut cur_line_no = 0usize;
    let mut cur_author = String::new();
    let mut cur_ts = 0i64;
    let mut cur_summary = String::new();

    for raw in text.lines() {
        if let Some(code) = raw.strip_prefix('\t') {
            lines.push(BlameLine {
                line_no: cur_line_no,
                short_oid: cur_oid.chars().take(7).collect(),
                author: cur_author.clone(),
                timestamp_epoch: cur_ts,
                summary: cur_summary.clone(),
                content: code.to_string(),
            });
        } else if let Some(first_tok) = raw.split_whitespace().next() {
            if first_tok.len() == 40 && first_tok.chars().all(|c| c.is_ascii_hexdigit()) {
                cur_oid = first_tok.to_string();
                let mut parts = raw.split_whitespace();
                let _ = parts.next();
                let _ = parts.next();
                cur_line_no = parts.next().and_then(|s| s.parse().ok()).unwrap_or(lines.len() + 1);
            } else if let Some(a) = raw.strip_prefix("author ") {
                cur_author = a.to_string();
            } else if let Some(t) = raw.strip_prefix("author-time ") {
                cur_ts = t.trim().parse().unwrap_or(0);
            } else if let Some(s) = raw.strip_prefix("summary ") {
                cur_summary = s.to_string();
            }
        }
    }

    Ok((lines, ev))
}

pub fn pickaxe_search(
    repo_path: &Path,
    query: &str,
    is_regex: bool,
) -> Result<(Vec<PickaxeHit>, GitCommandEvent), GitCliError> {
    let flag = if is_regex { "-G" } else { "-S" };
    let (out, ev) = run_git(
        repo_path,
        &[
            "log",
            "-n",
            "50",
            flag,
            query,
            "--format=%H%x09%h%x09%an%x09%at%x09%s",
        ],
    )?;
    if !out.status.success() {
        return Ok((Vec::new(), ev));
    }

    let hits = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter(|l| !l.trim().is_empty())
        .filter_map(|line| {
            let mut cols = line.splitn(5, '\t');
            Some(PickaxeHit {
                oid: cols.next()?.trim().to_string(),
                short_oid: cols.next()?.trim().to_string(),
                author: cols.next()?.trim().to_string(),
                timestamp_epoch: cols.next()?.trim().parse().unwrap_or(0),
                summary: cols.next().unwrap_or("").trim().to_string(),
            })
        })
        .collect();

    Ok((hits, ev))
}

pub fn debug_gitignore(
    repo_path: &Path,
    file_path: &str,
) -> Result<(IgnoreRuleMatch, GitCommandEvent), GitCliError> {
    let (out, ev) = run_git(repo_path, &["check-ignore", "-v", "--", file_path])?;
    let stdout = String::from_utf8_lossy(&out.stdout);
    let line = stdout.lines().next().unwrap_or("").trim();
    if out.status.success() && !line.is_empty() {
        // Format: <source>:<line_no>:<pattern>\t<path>
        let (rule_part, matched_path) = line.split_once('\t').unwrap_or((line, file_path));
        let mut parts = rule_part.splitn(3, ':');
        let source_file = parts.next().map(|s| s.to_string());
        let line_no = parts.next().and_then(|s| s.parse::<usize>().ok());
        let pattern = parts.next().map(|s| s.to_string());
        Ok((
            IgnoreRuleMatch {
                path: matched_path.to_string(),
                ignored: true,
                source_file,
                line_no,
                pattern,
            },
            ev,
        ))
    } else {
        Ok((
            IgnoreRuleMatch {
                path: file_path.to_string(),
                ignored: false,
                source_file: None,
                line_no: None,
                pattern: None,
            },
            ev,
        ))
    }
}

pub fn analyze_repo_bloat(
    repo_path: &Path,
    limit: usize,
) -> Result<(Vec<BloatObject>, GitCommandEvent), GitCliError> {
    let (rev_out, ev) = run_git(repo_path, &["rev-list", "--objects", "--all"])?;
    if !rev_out.status.success() {
        return Ok((Vec::new(), ev));
    }

    let mut oid_to_path: HashMap<String, String> = HashMap::new();
    let mut oids_input = String::new();
    for line in String::from_utf8_lossy(&rev_out.stdout).lines() {
        let mut parts = line.splitn(2, ' ');
        if let (Some(oid), Some(path)) = (parts.next(), parts.next()) {
            let trimmed_path = path.trim();
            if !trimmed_path.is_empty() && !oid_to_path.contains_key(oid) {
                oid_to_path.insert(oid.to_string(), trimmed_path.to_string());
                oids_input.push_str(oid);
                oids_input.push('\n');
            }
        }
    }

    if oids_input.is_empty() {
        return Ok((Vec::new(), ev));
    }

    let (cat_out, cat_ev) = crate::run_git_with_stdin(
        repo_path,
        &["cat-file", "--batch-check=%(objectname) %(objecttype) %(objectsize)"],
        oids_input.as_bytes(),
    )?;
    let mut top: BTreeMap<(u64, String), BloatObject> = BTreeMap::new();

    for line in String::from_utf8_lossy(&cat_out.stdout).lines() {
        let mut cols = line.split_whitespace();
        let (Some(oid), Some(kind), Some(size_s)) = (cols.next(), cols.next(), cols.next()) else {
            continue;
        };
        if kind != "blob" {
            continue;
        }
        let size_bytes = size_s.parse::<u64>().unwrap_or(0);
        if let Some(path) = oid_to_path.get(oid) {
            top.insert(
                (size_bytes, oid.to_string()),
                BloatObject {
                    oid: oid.to_string(),
                    size_bytes,
                    path: path.clone(),
                },
            );
        }
    }

    let items: Vec<BloatObject> = top
        .into_values()
        .rev()
        .take(limit.clamp(1, 50))
        .collect();
    Ok((items, cat_ev))
}

// ============================================================================
// Opt-in Forge Bridge (gh / glab CLI reuse) & Multi-Repo Batch Fetch
// ============================================================================

fn compute_checks_state(rollup: Option<&serde_json::Value>) -> String {
    let Some(items) = rollup.and_then(|v| v.as_array()) else {
        return "none".to_string();
    };
    if items.is_empty() {
        return "none".to_string();
    }
    let mut has_pending = false;
    let mut has_success = false;
    for item in items {
        let conclusion = item
            .get("conclusion")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_ascii_uppercase();
        let state = item
            .get("state")
            .or_else(|| item.get("status"))
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_ascii_uppercase();

        let token = if !conclusion.is_empty() { &conclusion } else { &state };
        if matches!(
            token.as_str(),
            "FAILURE" | "ERROR" | "TIMED_OUT" | "CANCELLED" | "ACTION_REQUIRED" | "STARTUP_FAILURE"
        ) {
            return token.clone();
        }
        if matches!(
            token.as_str(),
            "PENDING" | "IN_PROGRESS" | "QUEUED" | "WAITING" | "REQUESTED"
        ) {
            has_pending = true;
        } else if matches!(token.as_str(), "SUCCESS" | "NEUTRAL" | "SKIPPED") {
            has_success = true;
        }
    }
    if has_pending {
        "PENDING".to_string()
    } else if has_success {
        "SUCCESS".to_string()
    } else {
        "none".to_string()
    }
}

fn parse_gh_pr_value(v: &serde_json::Value) -> ForgePullRequest {
    let checks_state = compute_checks_state(v.get("statusCheckRollup"));
    ForgePullRequest {
        number: v.get("number").and_then(|n| n.as_u64()).unwrap_or(0),
        title: v.get("title").and_then(|s| s.as_str()).unwrap_or("").to_string(),
        state: v
            .get("state")
            .and_then(|s| s.as_str())
            .unwrap_or("OPEN")
            .to_string(),
        head_ref: v
            .get("headRefName")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_string(),
        author: v
            .get("author")
            .and_then(|a| a.get("login"))
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_string(),
        url: v.get("url").and_then(|s| s.as_str()).unwrap_or("").to_string(),
        checks_state,
        base_ref: v
            .get("baseRefName")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_string(),
        is_draft: v.get("isDraft").and_then(|b| b.as_bool()).unwrap_or(false),
        additions: v.get("additions").and_then(|n| n.as_u64()).unwrap_or(0),
        deletions: v.get("deletions").and_then(|n| n.as_u64()).unwrap_or(0),
        changed_files: v.get("changedFiles").and_then(|n| n.as_u64()).unwrap_or(0),
        review_decision: v
            .get("reviewDecision")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_string(),
        updated_at: v
            .get("updatedAt")
            .and_then(|s| s.as_str())
            .unwrap_or("")
            .to_string(),
        body: v.get("body").and_then(|s| s.as_str()).unwrap_or("").to_string(),
    }
}

pub fn fetch_forge_prs(
    repo_path: &Path,
) -> Result<(Vec<ForgePullRequest>, GitCommandEvent), GitCliError> {
    let timeout = Duration::from_secs(8);
    if let Ok((out, ev)) = run_program_with_timeout(
        "gh",
        repo_path,
        &[
            "pr",
            "list",
            "--state",
            "open",
            "--limit",
            "25",
            "--json",
            "number,title,state,headRefName,baseRefName,author,url,statusCheckRollup,isDraft,additions,deletions,changedFiles,reviewDecision,updatedAt,body",
        ],
        timeout,
    ) {
        if out.status.success() {
            if let Ok(arr) = serde_json::from_slice::<Vec<serde_json::Value>>(&out.stdout) {
                let prs = arr.iter().map(parse_gh_pr_value).collect();
                return Ok((prs, ev));
            }
        }
    }

    if let Ok((out, ev)) =
        run_program_with_timeout("glab", repo_path, &["mr", "list", "-F", "json"], timeout)
    {
        if out.status.success() {
            if let Ok(arr) = serde_json::from_slice::<Vec<serde_json::Value>>(&out.stdout) {
                let prs = arr
                    .iter()
                    .map(|v| ForgePullRequest {
                        number: v.get("iid").and_then(|n| n.as_u64()).unwrap_or(0),
                        title: v.get("title").and_then(|s| s.as_str()).unwrap_or("").to_string(),
                        state: v
                            .get("state")
                            .and_then(|s| s.as_str())
                            .unwrap_or("opened")
                            .to_ascii_uppercase(),
                        head_ref: v
                            .get("source_branch")
                            .and_then(|s| s.as_str())
                            .unwrap_or("")
                            .to_string(),
                        author: v
                            .get("author")
                            .and_then(|a| a.get("username"))
                            .and_then(|s| s.as_str())
                            .unwrap_or("")
                            .to_string(),
                        url: v
                            .get("web_url")
                            .and_then(|s| s.as_str())
                            .unwrap_or("")
                            .to_string(),
                        checks_state: "none".to_string(),
                        base_ref: v
                            .get("target_branch")
                            .and_then(|s| s.as_str())
                            .unwrap_or("")
                            .to_string(),
                        is_draft: v.get("draft").and_then(|b| b.as_bool()).unwrap_or(false),
                        additions: 0,
                        deletions: 0,
                        changed_files: 0,
                        review_decision: String::new(),
                        updated_at: v
                            .get("updated_at")
                            .and_then(|s| s.as_str())
                            .unwrap_or("")
                            .to_string(),
                        body: v
                            .get("description")
                            .and_then(|s| s.as_str())
                            .unwrap_or("")
                            .to_string(),
                    })
                    .collect();
                return Ok((prs, ev));
            }
        }
    }

    let (_, ev) = run_git(repo_path, &["remote", "-v"])?;
    Ok((Vec::new(), ev))
}

pub fn get_pr_detail(
    repo_path: &Path,
    pr_number: u64,
) -> Result<(PrDetail, GitCommandEvent), GitCliError> {
    let pr_str = pr_number.to_string();
    let (out, ev) = run_program_with_timeout(
        "gh",
        repo_path,
        &[
            "pr",
            "view",
            &pr_str,
            "--json",
            "number,title,state,headRefName,baseRefName,author,url,statusCheckRollup,isDraft,additions,deletions,changedFiles,reviewDecision,updatedAt,body,files",
        ],
        Duration::from_secs(10),
    )?;
    if !out.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("gh pr view {pr_number}"),
            exit_code: ev.exit_code,
            stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    let v: serde_json::Value =
        serde_json::from_slice(&out.stdout).map_err(|e| GitCliError::CommandFailed {
            command: format!("gh pr view {pr_number}"),
            exit_code: 1,
            stderr: format!("Invalid JSON from gh pr view: {e}"),
        })?;

    let pr = parse_gh_pr_value(&v);

    let checks = v
        .get("statusCheckRollup")
        .and_then(|c| c.as_array())
        .map(|arr| {
            arr.iter()
                .map(|item| PrCheckItem {
                    name: item
                        .get("name")
                        .or_else(|| item.get("context"))
                        .and_then(|s| s.as_str())
                        .unwrap_or("Check")
                        .to_string(),
                    status: item
                        .get("status")
                        .or_else(|| item.get("state"))
                        .and_then(|s| s.as_str())
                        .unwrap_or("")
                        .to_string(),
                    conclusion: item
                        .get("conclusion")
                        .and_then(|s| s.as_str())
                        .unwrap_or("")
                        .to_string(),
                })
                .collect()
        })
        .unwrap_or_default();

    let files = v
        .get("files")
        .and_then(|f| f.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|item| {
                    let path = item.get("path")?.as_str()?.to_string();
                    Some(CommitChangedFile {
                        path,
                        status: "M".to_string(),
                        additions: item.get("additions").and_then(|n| n.as_u64()).unwrap_or(0) as usize,
                        deletions: item.get("deletions").and_then(|n| n.as_u64()).unwrap_or(0) as usize,
                    })
                })
                .collect()
        })
        .unwrap_or_default();

    Ok((PrDetail { pr, checks, files }, ev))
}

pub fn extract_file_diff_from_patch(multi_patch: &str, target_path: &str) -> String {
    let norm_target = target_path.replace('\\', "/");
    let b_needle = format!(" b/{norm_target}");
    let a_needle = format!(" a/{norm_target} ");

    let mut current = String::new();
    let mut matched = false;
    for line in multi_patch.split_inclusive('\n') {
        if line.starts_with("diff --git ") {
            if matched && !current.is_empty() {
                return current;
            }
            current.clear();
            let header = line.trim_end_matches(&['\r', '\n'][..]);
            matched = header.ends_with(&b_needle)
                || header.contains(&a_needle)
                || header
                    .split_whitespace()
                    .any(|tok| tok.trim_start_matches("b/").trim_start_matches("a/") == norm_target);
        }
        if matched {
            current.push_str(line);
        }
    }
    if matched {
        current
    } else {
        String::new()
    }
}

pub fn get_pr_file_diff(
    repo_path: &Path,
    pr_number: u64,
    file_path: &str,
) -> Result<(FileDiff, GitCommandEvent), GitCliError> {
    let pr_str = pr_number.to_string();
    let (out, ev) = run_program_with_timeout(
        "gh",
        repo_path,
        &["pr", "diff", &pr_str],
        Duration::from_secs(12),
    )?;
    if !out.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("gh pr diff {pr_number}"),
            exit_code: ev.exit_code,
            stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }
    let full_patch = String::from_utf8_lossy(&out.stdout);
    let slice = extract_file_diff_from_patch(&full_patch, file_path);
    Ok((gcosmos_diff::parse_unified_diff(file_path, &slice, false), ev))
}

pub fn checkout_pr(
    repo_path: &Path,
    pr_number: u64,
    head_ref: &str,
) -> Result<MutationResult, GitCliError> {
    let pr_str = pr_number.to_string();
    if let Ok((out, ev)) = run_program_with_timeout(
        "gh",
        repo_path,
        &["pr", "checkout", &pr_str],
        Duration::from_secs(15),
    ) {
        if out.status.success() {
            return ensure_success(out, ev, &format!("Checked out PR #{pr_number}"));
        }
    }

    let _ = run_git(repo_path, &["fetch", "origin", head_ref]);
    let (out, ev) = run_git(repo_path, &["checkout", head_ref])?;
    ensure_success(out, ev, &format!("Checked out {head_ref} for PR #{pr_number}"))
}

fn sanitize_pr_branch_suffix(head_ref: &str) -> String {
    let tail = head_ref.rsplit('/').next().unwrap_or(head_ref);
    let cleaned: String = tail
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c
            } else {
                '-'
            }
        })
        .collect();
    let trimmed = cleaned.trim_matches('-');
    if trimmed.is_empty() {
        "head".to_string()
    } else {
        trimmed.chars().take(36).collect()
    }
}

pub fn open_pr_worktree(
    repo_path: &Path,
    pr_number: u64,
    head_ref: &str,
    worktree_path: &Path,
) -> Result<MutationResult, GitCliError> {
    let local_branch = format!("pr-{pr_number}-{}", sanitize_pr_branch_suffix(head_ref));
    let pull_refspec = format!("pull/{pr_number}/head:{local_branch}");

    // Ensure local_branch exists and points to the PR head without forcing if checked out.
    let fetch_pr = run_program_with_timeout(
        "git",
        repo_path,
        &["fetch", "origin", &pull_refspec],
        Duration::from_secs(15),
    );
    let branch_to_use = match fetch_pr {
        Ok((out, _)) if out.status.success() => local_branch.clone(),
        _ => {
            if !head_ref.trim().is_empty() {
                let fallback_spec = format!("{head_ref}:{local_branch}");
                let _ = run_program_with_timeout(
                    "git",
                    repo_path,
                    &["fetch", "origin", &fallback_spec],
                    Duration::from_secs(15),
                );
            }
            let verify_local = run_git(repo_path, &["rev-parse", "--verify", &format!("refs/heads/{local_branch}")]);
            if verify_local.map(|(o, _)| o.status.success()).unwrap_or(false) {
                local_branch.clone()
            } else {
                head_ref.to_string()
            }
        }
    };

    let wt_str = worktree_path.display().to_string();
    let (out, ev) = run_git(repo_path, &["worktree", "add", &wt_str, &branch_to_use])?;
    ensure_success(out, ev, &format!("Opened PR #{pr_number} worktree at {wt_str}"))
}

// ============================================================================
// Git Config Settings (Global & Local)
// ============================================================================

fn read_scoped_git_config(cwd: &Path, scope_flag: &str, key: &str) -> Option<String> {
    let (out, _) = run_git(cwd, &["config", scope_flag, "--get", key]).ok()?;
    if out.status.success() {
        let val = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if val.is_empty() {
            None
        } else {
            Some(val)
        }
    } else {
        None
    }
}

fn write_scoped_git_config(
    cwd: &Path,
    scope_flag: &str,
    key: &str,
    value: Option<&str>,
) -> Result<Option<GitCommandEvent>, GitCliError> {
    match value.map(str::trim).filter(|s| !s.is_empty()) {
        Some(val) => {
            let (out, ev) = run_git(cwd, &["config", scope_flag, key, val])?;
            if !out.status.success() {
                return Err(GitCliError::CommandFailed {
                    command: format!("git config {scope_flag} {key}"),
                    exit_code: ev.exit_code,
                    stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
                });
            }
            Ok(Some(ev))
        }
        None => {
            let (out, ev) = run_git(cwd, &["config", scope_flag, "--unset", key])?;
            // Exit code 5 means key was not present — treat as benign no-op.
            if !out.status.success() && ev.exit_code != 5 {
                return Err(GitCliError::CommandFailed {
                    command: format!("git config {scope_flag} --unset {key}"),
                    exit_code: ev.exit_code,
                    stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
                });
            }
            Ok(Some(ev))
        }
    }
}

fn resolve_config_cwd(repo_path: Option<&Path>, global: bool) -> std::path::PathBuf {
    if !global {
        if let Some(p) = repo_path {
            return p.to_path_buf();
        }
    }
    if let Some(p) = repo_path.filter(|p| p.exists()) {
        return p.to_path_buf();
    }
    std::env::current_dir().unwrap_or_else(|_| std::env::temp_dir())
}

pub fn read_git_config_settings(
    repo_path: Option<&Path>,
    global: bool,
) -> Result<(GitConfigSettings, GitCommandEvent), GitCliError> {
    let cwd = resolve_config_cwd(repo_path, global);
    let scope_flag = if global { "--global" } else { "--local" };
    let (_, ev) = run_git(&cwd, &["config", scope_flag, "--list"])?;

    let settings = GitConfigSettings {
        scope: if global { "global" } else { "local" }.to_string(),
        user_name: read_scoped_git_config(&cwd, scope_flag, "user.name"),
        user_email: read_scoped_git_config(&cwd, scope_flag, "user.email"),
        default_branch: read_scoped_git_config(&cwd, scope_flag, "init.defaultBranch"),
        pull_rebase: read_scoped_git_config(&cwd, scope_flag, "pull.rebase"),
        fetch_prune: read_scoped_git_config(&cwd, scope_flag, "fetch.prune"),
        core_autocrlf: read_scoped_git_config(&cwd, scope_flag, "core.autocrlf"),
        commit_gpgsign: read_scoped_git_config(&cwd, scope_flag, "commit.gpgsign"),
        push_auto_setup_remote: read_scoped_git_config(&cwd, scope_flag, "push.autoSetupRemote"),
    };
    Ok((settings, ev))
}

pub fn write_git_config_settings(
    repo_path: Option<&Path>,
    global: bool,
    cfg: &GitConfigSettings,
) -> Result<MutationResult, GitCliError> {
    let cwd = resolve_config_cwd(repo_path, global);
    let scope_flag = if global { "--global" } else { "--local" };
    let pairs: [(&str, Option<&str>); 8] = [
        ("user.name", cfg.user_name.as_deref()),
        ("user.email", cfg.user_email.as_deref()),
        ("init.defaultBranch", cfg.default_branch.as_deref()),
        ("pull.rebase", cfg.pull_rebase.as_deref()),
        ("fetch.prune", cfg.fetch_prune.as_deref()),
        ("core.autocrlf", cfg.core_autocrlf.as_deref()),
        ("commit.gpgsign", cfg.commit_gpgsign.as_deref()),
        ("push.autoSetupRemote", cfg.push_auto_setup_remote.as_deref()),
    ];

    let mut last_ev: Option<GitCommandEvent> = None;
    for (key, val) in pairs {
        if let Some(ev) = write_scoped_git_config(&cwd, scope_flag, key, val)? {
            last_ev = Some(ev);
        }
    }

    let ev = match last_ev {
        Some(e) => e,
        None => run_git(&cwd, &["config", scope_flag, "--list"])?.1,
    };

    Ok(MutationResult {
        ok: true,
        summary: format!(
            "Saved {} Git configuration",
            if global { "global" } else { "repository" }
        ),
        command_event: ev,
    })
}

pub fn batch_fetch_repos(repo_paths: &[String]) -> Vec<(String, bool, String)> {
    let fetch_one = |p: &String| {
        let fetched = run_program_with_timeout(
            "git",
            Path::new(p),
            &["fetch", "--all", "--prune"],
            Duration::from_secs(90),
        );
        match fetched {
            Ok((out, _)) if out.status.success() => (p.clone(), true, "Fetched".to_string()),
            Ok((out, _)) => (p.clone(), false, clean_output(&out.stderr)),
            Err(e) => (p.clone(), false, e.to_string()),
        }
    };
    // A few at a time: one slow or offline remote should not hold up every other project.
    let mut results = Vec::with_capacity(repo_paths.len());
    for group in repo_paths.chunks(4) {
        std::thread::scope(|scope| {
            let running: Vec<_> = group.iter().map(|p| scope.spawn(|| fetch_one(p))).collect();
            for (handle, path) in running.into_iter().zip(group) {
                results.push(
                    handle
                        .join()
                        .unwrap_or_else(|_| (path.clone(), false, "Fetch crashed".to_string())),
                );
            }
        });
    }
    results
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{create_commit, stage_files};
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_repo(name: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("gcosmos_p6_{name}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        run_git(&dir, &["init", "-b", "main"]).unwrap();
        run_git(&dir, &["config", "user.name", "Phase6 Tester"]).unwrap();
        run_git(&dir, &["config", "user.email", "p6@cosmos.dev"]).unwrap();
        dir
    }

    #[test]
    fn bisect_archaeology_blame_pickaxe_gitignore_and_bloat() {
        let dir = make_repo("arch");
        fs::write(dir.join(".gitignore"), "*.log\n").unwrap();
        fs::write(dir.join("app.rs"), "fn v() -> i32 { 1 }\n").unwrap();
        stage_files(&dir, &[".gitignore".to_string(), "app.rs".to_string()]).unwrap();
        create_commit(&dir, "v1 good", None, false).unwrap();

        fs::write(dir.join("app.rs"), "fn v() -> i32 { 42 }\n").unwrap();
        fs::write(dir.join("big.bin"), vec![b'x'; 4096]).unwrap();
        stage_files(&dir, &["app.rs".to_string(), "big.bin".to_string()]).unwrap();
        create_commit(&dir, "v2 regression with secret_needle", None, false).unwrap();

        // Gitignore debugger
        let ig = debug_gitignore(&dir, "debug.log").unwrap().0;
        assert!(ig.ignored);
        assert_eq!(ig.pattern.as_deref(), Some("*.log"));

        // File history & read at commit
        let (hist, _) = file_history(&dir, "app.rs", 10).unwrap();
        assert_eq!(hist.len(), 2);
        let (old_src, _) = read_file_at_commit(&dir, &hist[1].oid, "app.rs").unwrap();
        assert!(old_src.contains("1"));

        // Blame
        let (blame, _) = blame_file(&dir, "app.rs").unwrap();
        assert_eq!(blame.len(), 1);
        assert!(blame[0].content.contains("42"));

        // Pickaxe
        let (hits, _) = pickaxe_search(&dir, "42", false).unwrap();
        assert_eq!(hits.len(), 1);

        // Bloat radar
        let (bloat, _) = analyze_repo_bloat(&dir, 5).unwrap();
        assert_eq!(bloat[0].path, "big.bin");
        assert_eq!(bloat[0].size_bytes, 4096);

        // Bisect start -> mark -> reset
        bisect_start(&dir, "HEAD", &hist[1].oid).unwrap();
        let st = get_bisect_state(&dir).unwrap().0;
        assert!(st.active);
        bisect_reset(&dir).unwrap();
        assert!(!get_bisect_state(&dir).unwrap().0.active);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn local_git_config_settings_round_trip_and_unset() {
        let dir = make_repo("cfg");
        let cfg = GitConfigSettings {
            scope: "local".to_string(),
            user_name: Some("Cosmos Dev".to_string()),
            user_email: Some("dev@gcosmos.app".to_string()),
            default_branch: Some("main".to_string()),
            pull_rebase: Some("true".to_string()),
            fetch_prune: Some("true".to_string()),
            core_autocrlf: Some("false".to_string()),
            commit_gpgsign: Some("false".to_string()),
            push_auto_setup_remote: Some("true".to_string()),
        };
        write_git_config_settings(Some(&dir), false, &cfg).unwrap();
        let (read_back, _) = read_git_config_settings(Some(&dir), false).unwrap();
        assert_eq!(read_back.user_name.as_deref(), Some("Cosmos Dev"));
        assert_eq!(read_back.user_email.as_deref(), Some("dev@gcosmos.app"));
        assert_eq!(read_back.pull_rebase.as_deref(), Some("true"));
        assert_eq!(read_back.push_auto_setup_remote.as_deref(), Some("true"));

        // Unset pull.rebase and fetch.prune by passing None / empty
        let cleared = GitConfigSettings {
            pull_rebase: Some("".to_string()),
            fetch_prune: None,
            ..read_back
        };
        write_git_config_settings(Some(&dir), false, &cleared).unwrap();
        let (after_unset, _) = read_git_config_settings(Some(&dir), false).unwrap();
        assert_eq!(after_unset.pull_rebase, None);
        assert_eq!(after_unset.fetch_prune, None);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn extract_file_diff_from_multi_file_patch() {
        let patch = concat!(
            "diff --git a/src/one.rs b/src/one.rs\n",
            "index 111..222 100644\n",
            "--- a/src/one.rs\n",
            "+++ b/src/one.rs\n",
            "@@ -1 +1 @@\n",
            "-old\n",
            "+new\n",
            "diff --git a/src/two.ts b/src/two.ts\n",
            "index 333..444 100644\n",
            "--- a/src/two.ts\n",
            "+++ b/src/two.ts\n",
            "@@ -1 +1 @@\n",
            "-const a = 1;\n",
            "+const a = 2;\n"
        );
        let two = extract_file_diff_from_patch(patch, "src/two.ts");
        assert!(two.contains("diff --git a/src/two.ts b/src/two.ts"));
        assert!(two.contains("+const a = 2;"));
        assert!(!two.contains("src/one.rs"));
    }
}
