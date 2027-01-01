pub mod phase4;
pub mod phase5;
pub mod phase6;
mod process;

pub use phase4::*;
pub use phase5::*;
pub use phase6::*;
pub use process::{
    redact_arg, run_git, run_git_with_index, run_git_with_stdin, run_process, run_program,
    run_program_with_timeout,
};
pub(crate) use process::{clean_output, next_event_id};

use std::path::Path;
use std::process::Output;
use std::time::{Duration, Instant};

use chrono::Utc;
use gcosmos_core::{
    BranchNetSummary, CommitChangedFile, CommitDetail, CommitNode, DryRunOutcome, DryRunPreview,
    FileDiff, ForgeCliStatus, GitCommandEvent, MutationResult, StashEntry,
};
use gcosmos_diff::{parse_unified_diff, synthesize_untracked_file_diff};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum GitCliError {
    #[error("failed to spawn `{program}`: {source}")]
    Spawn {
        program: String,
        #[source]
        source: std::io::Error,
    },
    #[error("git command `{command}` failed (exit {exit_code}): {stderr}")]
    CommandFailed {
        command: String,
        exit_code: i32,
        stderr: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GitBinaryInfo {
    pub executable: String,
    pub raw_version: String,
    pub major: u32,
    pub minor: u32,
    pub patch: u32,
    pub supports_merge_tree: bool,
    pub supports_update_refs: bool,
}

fn ensure_success(
    output: Output,
    event: GitCommandEvent,
    action_label: &str,
) -> Result<MutationResult, GitCliError> {
    if output.status.success() {
        let stdout_trim = clean_output(&output.stdout);
        let stderr_trim = clean_output(&output.stderr);
        let detail = if !stdout_trim.is_empty() {
            stdout_trim
        } else if !stderr_trim.is_empty() {
            stderr_trim
        } else {
            "Done".to_string()
        };
        Ok(MutationResult {
            ok: true,
            summary: format!("{action_label}: {detail}"),
            command_event: event,
        })
    } else {
        let stderr_trim = clean_output(&output.stderr);
        let stdout_trim = clean_output(&output.stdout);
        Err(GitCliError::CommandFailed {
            command: format!("git {}", event.args_redacted.join(" ")),
            exit_code: event.exit_code,
            stderr: if stderr_trim.is_empty() {
                stdout_trim
            } else {
                stderr_trim
            },
        })
    }
}

pub fn parse_git_version(raw: &str) -> Option<(u32, u32, u32)> {
    // Handles strings like: "git version 2.39.1.windows.1" or "git version 2.47.0"
    let version_token = raw.split_whitespace().nth(2)?;
    let mut parts = version_token.split('.');
    let major: u32 = parts.next()?.parse().ok()?;
    let minor: u32 = parts.next()?.parse().ok()?;
    let patch_raw = parts.next().unwrap_or("0");
    let patch: u32 = patch_raw
        .chars()
        .take_while(|c| c.is_ascii_digit())
        .collect::<String>()
        .parse()
        .unwrap_or(0);
    Some((major, minor, patch))
}

pub fn detect_git_info() -> Result<GitBinaryInfo, GitCliError> {
    let cwd = std::env::current_dir().unwrap_or_else(|_| Path::new(".").to_path_buf());
    let (output, _) = run_git(&cwd, &["--version"])?;
    let raw_version = String::from_utf8_lossy(&output.stdout).trim().to_string();
    let (major, minor, patch) = parse_git_version(&raw_version).unwrap_or((0, 0, 0));
    let supports_modern = (major, minor) >= (2, 38);

    Ok(GitBinaryInfo {
        executable: "git".to_string(),
        raw_version,
        major,
        minor,
        patch,
        supports_merge_tree: supports_modern,
        supports_update_refs: supports_modern,
    })
}

pub fn read_git_config_value(cwd: &Path, key: &str) -> Option<String> {
    let (output, _) = run_git(cwd, &["config", "--get", key]).ok()?;
    if output.status.success() {
        let value = String::from_utf8_lossy(&output.stdout).trim().to_string();
        if value.is_empty() {
            None
        } else {
            Some(value)
        }
    } else {
        None
    }
}

/// Runs an in-memory 3-way merge simulation via `git merge-tree --write-tree --name-only`
/// without mutating the working tree or `.git/index`.
pub fn dry_run_merge_tree(
    repo_path: &Path,
    base_ref: &str,
    head_ref: &str,
) -> Result<(DryRunPreview, GitCommandEvent), GitCliError> {
    let started = Instant::now();

    if let Ok(info) = detect_git_info() {
        if !info.supports_merge_tree {
            let preview = DryRunPreview {
                base_ref: base_ref.to_string(),
                head_ref: head_ref.to_string(),
                outcome: DryRunOutcome::Unsupported {
                    reason: format!(
                        "`git merge-tree --write-tree` requires Git >= 2.38 (found {})",
                        info.raw_version
                    ),
                },
                duration_ms: started.elapsed().as_millis() as u64,
            };
            let (_, ev) = run_git(repo_path, &["--version"])?;
            return Ok((preview, ev));
        }
    }

    let (output, event) = run_git(
        repo_path,
        &["merge-tree", "--write-tree", "--name-only", base_ref, head_ref],
    )?;

    let duration_ms = started.elapsed().as_millis() as u64;
    let stdout_str = String::from_utf8_lossy(&output.stdout);
    let stderr_str = String::from_utf8_lossy(&output.stderr);

    let outcome = match output.status.code() {
        Some(0) => {
            let tree_oid = stdout_str.lines().next().unwrap_or("").trim().to_string();
            DryRunOutcome::CleanMerge { tree_oid }
        }
        Some(1) => {
            // Line 1 is the tree OID; subsequent non-empty lines before the blank separator are conflicted paths;
            // lines after the blank separator are informational conflict messages.
            let mut lines = stdout_str.lines();
            let _tree_oid = lines.next();
            let mut conflicted_paths = Vec::new();
            let mut messages = Vec::new();
            let mut in_messages = false;

            for line in lines {
                let trimmed = line.trim();
                if trimmed.is_empty() {
                    in_messages = true;
                    continue;
                }
                if in_messages {
                    messages.push(trimmed.to_string());
                } else {
                    conflicted_paths.push(trimmed.to_string());
                }
            }

            DryRunOutcome::Conflicts {
                conflicted_paths,
                messages,
            }
        }
        _ => DryRunOutcome::Error {
            message: if stderr_str.trim().is_empty() {
                stdout_str.trim().to_string()
            } else {
                stderr_str.trim().to_string()
            },
        },
    };

    Ok((
        DryRunPreview {
            base_ref: base_ref.to_string(),
            head_ref: head_ref.to_string(),
            outcome,
            duration_ms,
        },
        event,
    ))
}

fn check_single_forge_cli(program: &str) -> ForgeCliStatus {
    let cwd = std::env::current_dir().unwrap_or_else(|_| Path::new(".").to_path_buf());
    let timeout = Duration::from_secs(3);
    let Ok((ver_out, _)) = run_program_with_timeout(program, &cwd, &["--version"], timeout) else {
        return ForgeCliStatus {
            name: program.to_string(),
            installed: false,
            version: None,
            authenticated: false,
            account_hint: None,
        };
    };

    if !ver_out.status.success() {
        return ForgeCliStatus {
            name: program.to_string(),
            installed: false,
            version: None,
            authenticated: false,
            account_hint: None,
        };
    }

    let version_line = String::from_utf8_lossy(&ver_out.stdout)
        .lines()
        .next()
        .unwrap_or("")
        .trim()
        .to_string();

    let (authenticated, account_hint) =
        match run_program_with_timeout(program, &cwd, &["auth", "status"], timeout) {
        Ok((auth_out, _)) => {
            let combined = format!(
                "{}\n{}",
                String::from_utf8_lossy(&auth_out.stdout),
                String::from_utf8_lossy(&auth_out.stderr)
            );
            let authed = auth_out.status.success();
            let hint = combined
                .lines()
                .find(|l| l.contains("Logged in to") || l.contains("account"))
                .map(|l| l.trim().to_string());
            (authed, hint)
        }
        Err(_) => (false, None),
    };

    ForgeCliStatus {
        name: program.to_string(),
        installed: true,
        version: Some(version_line),
        authenticated,
        account_hint,
    }
}

pub fn detect_forge_clis() -> Vec<ForgeCliStatus> {
    vec![check_single_forge_cli("gh"), check_single_forge_cli("glab")]
}

// ============================================================================
// Phase 1 & Phase 2: Diff Inspection, Partial Staging, Commits & Git Operations
// ============================================================================

/// Git reports a fully untracked folder as a single entry. Show which files it holds instead of an
/// empty diff.
fn describe_untracked_folder(
    repo_path: &Path,
    folder: &str,
) -> Result<(FileDiff, GitCommandEvent), GitCliError> {
    const MAX_LISTED: usize = 500;
    let (out, event) = run_git(
        repo_path,
        &["ls-files", "--others", "--exclude-standard", "--", folder],
    )?;
    let text = String::from_utf8_lossy(&out.stdout);
    let files: Vec<&str> = text.lines().filter(|l| !l.is_empty()).collect();
    let mut listing: String = files.iter().take(MAX_LISTED).map(|f| format!("{f}\n")).collect();
    if files.len() > MAX_LISTED {
        listing.push_str(&format!("... and {} more\n", files.len() - MAX_LISTED));
    }
    let mut diff = synthesize_untracked_file_diff(folder, listing.as_bytes());
    if let Some(hunk) = diff.hunks.first_mut() {
        hunk.header = format!("New folder with {} untracked file(s)", files.len());
    }
    Ok((diff, event))
}

pub fn diff_working_file(
    repo_path: &Path,
    file_path: &str,
    staged: bool,
    is_untracked: bool,
) -> Result<(FileDiff, GitCommandEvent), GitCliError> {
    if is_untracked && !staged {
        let started = Instant::now();
        let full_path = repo_path.join(file_path);
        if full_path.is_dir() {
            return describe_untracked_folder(repo_path, file_path);
        }
        let bytes = std::fs::read(&full_path).map_err(|source| GitCliError::Spawn {
            program: format!("read {file_path}"),
            source,
        })?;
        let diff = synthesize_untracked_file_diff(file_path, &bytes);
        let event = GitCommandEvent {
            id: next_event_id(),
            program: "fs (untracked preview)".to_string(),
            args_redacted: vec![file_path.to_string()],
            cwd: repo_path.display().to_string(),
            duration_ms: started.elapsed().as_millis() as u64,
            exit_code: 0,
            stdout_preview: format!("+{} lines", diff.additions),
            stderr_preview: String::new(),
            timestamp_utc: Utc::now().to_rfc3339(),
        };
        return Ok((diff, event));
    }

    let args: Vec<&str> = if staged {
        vec!["diff", "--cached", "--no-ext-diff", "--no-textconv", "--no-color", "--unified=3", "--", file_path]
    } else {
        vec!["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--unified=3", "--", file_path]
    };
    let (output, event) = run_git(repo_path, &args)?;
    let raw = String::from_utf8_lossy(&output.stdout);
    let diff = parse_unified_diff(file_path, &raw, staged);
    Ok((diff, event))
}

pub fn read_commit_detail(
    repo_path: &Path,
    oid: &str,
) -> Result<(CommitDetail, GitCommandEvent), GitCliError> {
    let format_arg = "--format=%H%n%P%n%an%n%ae%n%at%n%s%n%b%n---GCOSMOS-FILES---";
    // `-m --first-parent` makes merge commits list what they brought into the branch.
    let (output, event) = run_git(
        repo_path,
        &["show", "-m", "--first-parent", "--raw", "--numstat", format_arg, oid],
    )?;
    if !output.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git show {oid}"),
            exit_code: event.exit_code,
            stderr: String::from_utf8_lossy(&output.stderr).trim().to_string(),
        });
    }

    fn parse_show_detail(
        oid: &str,
        raw: &str,
    ) -> (CommitNode, String, Vec<CommitChangedFile>) {
        let (header_part, files_part) = raw
            .split_once("---GCOSMOS-FILES---")
            .unwrap_or((raw, ""));

        let mut lines = header_part.lines();
        let full_oid = lines.next().unwrap_or(oid).trim().to_string();
        let parents: Vec<String> = lines
            .next()
            .unwrap_or("")
            .split_whitespace()
            .map(|s| s.to_string())
            .collect();
        let author_name = lines.next().unwrap_or("").trim().to_string();
        let author_email = lines.next().unwrap_or("").trim().to_string();
        let timestamp_epoch = lines
            .next()
            .unwrap_or("0")
            .trim()
            .parse::<i64>()
            .unwrap_or(0);
        let summary = lines.next().unwrap_or("").trim().to_string();
        let body = lines.collect::<Vec<_>>().join("\n").trim().to_string();

        // `--raw` rows carry status and exact paths, `--numstat` rows the counts, in the same order.
        // Numstat alone abbreviates renames as `src/{old => new}.rs`, which is not a usable path.
        let mut changes: Vec<(String, String)> = Vec::new();
        let mut counts: Vec<(Option<usize>, Option<usize>)> = Vec::new();
        for line in files_part.lines() {
            let mut cols = line.split('\t');
            let Some(first) = cols.next() else { continue };
            if first.starts_with(':') {
                let status = match first.rsplit(' ').next().and_then(|s| s.chars().next()) {
                    Some('A') => "added",
                    Some('D') => "deleted",
                    Some('R') => "renamed",
                    Some('C') => "copied",
                    _ => "modified",
                };
                if let Some(path) = cols.next_back() {
                    changes.push((path.to_string(), status.to_string()));
                }
            } else if let Some(deleted) = cols.next() {
                counts.push((first.trim().parse().ok(), deleted.trim().parse().ok()));
            }
        }
        let files = changes
            .into_iter()
            .enumerate()
            .map(|(idx, (path, status))| {
                let (additions, deletions) = counts.get(idx).copied().unwrap_or((Some(0), Some(0)));
                CommitChangedFile {
                    path,
                    status: if additions.is_none() {
                        "binary".to_string()
                    } else {
                        status
                    },
                    additions: additions.unwrap_or(0),
                    deletions: deletions.unwrap_or(0),
                }
            })
            .collect();

        let commit = CommitNode {
            short_oid: full_oid.chars().take(7).collect(),
            oid: full_oid,
            parents,
            author_name,
            author_email,
            timestamp_epoch,
            summary,
            refs: Vec::new(),
        };
        (commit, body, files)
    }

    let text = String::from_utf8_lossy(&output.stdout).into_owned();
    let (commit, body, files) = parse_show_detail(oid, &text);

    Ok((
        CommitDetail {
            commit,
            body,
            files,
        },
        event,
    ))
}

pub fn diff_commit_file(
    repo_path: &Path,
    oid: &str,
    file_path: &str,
    full_context: bool,
) -> Result<(FileDiff, GitCommandEvent), GitCliError> {
    let mut args = vec![
        "show",
        "-m",
        "--first-parent",
        "--no-ext-diff",
        "--no-textconv",
        "--format=",
        "--no-color",
    ];
    if full_context {
        args.push("--unified=999999");
    } else {
        args.push("--unified=3");
    }
    args.push(oid);
    args.push("--");
    args.push(file_path);

    let (output, event) = run_git(repo_path, &args)?;
    if !output.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git show {oid} -- {file_path}"),
            exit_code: event.exit_code,
            stderr: String::from_utf8_lossy(&output.stderr).trim().to_string(),
        });
    }

    let raw = String::from_utf8_lossy(&output.stdout);
    let mut diff = parse_unified_diff(file_path, &raw, false);

    if full_context && diff.hunks.is_empty() && !diff.is_binary {
        let spec = format!("{oid}:{file_path}");
        if let Ok((blob_out, _)) = run_git(repo_path, &["show", &spec]) {
            if blob_out.status.success() {
                let text = String::from_utf8_lossy(&blob_out.stdout);
                let mut raw_lines: Vec<&str> = text.split('\n').collect();
                if raw_lines.len() > 1 && raw_lines.last() == Some(&"") {
                    raw_lines.pop();
                }
                if !raw_lines.is_empty() {
                    let lines: Vec<gcosmos_core::DiffLine> = raw_lines
                        .iter()
                        .enumerate()
                        .map(|(idx, line)| gcosmos_core::DiffLine {
                            kind: gcosmos_core::DiffLineKind::Context,
                            old_line_no: Some((idx + 1) as u32),
                            new_line_no: Some((idx + 1) as u32),
                            content: (*line).to_string(),
                            spans: Vec::new(),
                            no_newline: false,
                        })
                        .collect();
                    let count = lines.len() as u32;
                    diff.hunks.push(gcosmos_core::DiffHunk {
                        index: 0,
                        header: format!("@@ -1,{count} +1,{count} @@ (full file)"),
                        old_start: 1,
                        old_lines: count,
                        new_start: 1,
                        new_lines: count,
                        lines,
                    });
                }
            }
        }
    }

    Ok((diff, event))
}

pub fn read_branch_net_summary(repo_path: &Path) -> Result<Option<BranchNetSummary>, GitCliError> {
    let (head_out, _) = run_git(repo_path, &["rev-parse", "--verify", "HEAD"])?;
    if !head_out.status.success() {
        return Ok(None);
    }
    let head_oid = String::from_utf8_lossy(&head_out.stdout).trim().to_string();
    if head_oid.is_empty() {
        return Ok(None);
    }

    let head_ref: Option<String> = run_git(repo_path, &["symbolic-ref", "--short", "HEAD"])
        .ok()
        .and_then(|(o, _)| {
            if o.status.success() {
                let s = String::from_utf8_lossy(&o.stdout).trim().to_string();
                if s.is_empty() { None } else { Some(s) }
            } else {
                None
            }
        });

    let mut candidates: Vec<String> = Vec::new();
    if let Ok((oh_out, _)) = run_git(repo_path, &["symbolic-ref", "--short", "refs/remotes/origin/HEAD"]) {
        if oh_out.status.success() {
            let trimmed = String::from_utf8_lossy(&oh_out.stdout).trim().to_string();
            if !trimmed.is_empty() {
                candidates.push(trimmed);
            }
        }
    }
    for c in [
        "origin/development",
        "origin/main",
        "origin/master",
        "origin/develop",
        "development",
        "main",
        "master",
        "develop",
    ] {
        if !candidates.iter().any(|existing| existing == c) {
            candidates.push(c.to_string());
        }
    }

    let mut best_base: Option<(String, String, usize)> = None;
    for candidate in candidates {
        if let Some(ref hr) = head_ref {
            if &candidate == hr || candidate == format!("refs/heads/{hr}") {
                continue;
            }
        }
        let ref_spec = format!("{candidate}^{{commit}}");
        let Ok((ex_out, _)) = run_git(repo_path, &["rev-parse", "--verify", "--quiet", &ref_spec]) else {
            continue;
        };
        if !ex_out.status.success() {
            continue;
        }
        let Ok((mb_out, _)) = run_git(repo_path, &["merge-base", &candidate, &head_oid]) else {
            continue;
        };
        if !mb_out.status.success() {
            continue;
        }
        let mb = String::from_utf8_lossy(&mb_out.stdout).trim().to_string();
        if mb.is_empty() || mb == head_oid {
            continue;
        }
        let range = format!("{mb}..{head_oid}");
        if let Ok((cnt_out, _)) = run_git(repo_path, &["rev-list", "--count", &range]) {
            if cnt_out.status.success() {
                if let Ok(cnt) = String::from_utf8_lossy(&cnt_out.stdout).trim().parse::<usize>() {
                    if cnt > 0 && best_base.as_ref().is_none_or(|b| cnt < b.2) {
                        best_base = Some((candidate, mb, cnt));
                    }
                }
            }
        }
    }

    let mut base_ref = String::new();
    let mut base_oid = String::new();
    let mut commit_count = 0usize;

    if let Some((r, mb, cnt)) = best_base {
        base_ref = r;
        base_oid = mb;
        commit_count = cnt;
    } else if let Ok((rec_out, _)) = run_git(
        repo_path,
        &["rev-list", "--first-parent", "--since=48 hours ago", "-n", "15", &head_oid],
    ) {
        if rec_out.status.success() {
            let oids: Vec<String> = String::from_utf8_lossy(&rec_out.stdout)
                .lines()
                .map(|l| l.trim().to_string())
                .filter(|l| !l.is_empty())
                .collect();
            if let Some(oldest) = oids.last() {
                let p_spec = format!("{oldest}^");
                if let Ok((p_out, _)) = run_git(repo_path, &["rev-parse", "--verify", "--quiet", &p_spec]) {
                    if p_out.status.success() {
                        base_oid = String::from_utf8_lossy(&p_out.stdout).trim().to_string();
                        commit_count = oids.len();
                        base_ref = if oids.len() == 1 {
                            "latest commit".to_string()
                        } else {
                            format!("recent ({} commits)", oids.len())
                        };
                    }
                }
            }
        }
    }

    if base_oid.is_empty() {
        let p_spec = format!("{head_oid}^");
        if let Ok((p_out, _)) = run_git(repo_path, &["rev-parse", "--verify", "--quiet", &p_spec]) {
            if p_out.status.success() {
                base_oid = String::from_utf8_lossy(&p_out.stdout).trim().to_string();
                commit_count = 1;
                base_ref = "HEAD~1".to_string();
            }
        }
    }

    if base_oid.is_empty() {
        return Ok(None);
    }

    let mut status_by_path = std::collections::HashMap::<String, String>::new();
    if let Ok((st_out, _)) = run_git(
        repo_path,
        &["diff", "--name-status", "--no-renames", &base_oid, &head_oid],
    ) {
        if st_out.status.success() {
            for line in String::from_utf8_lossy(&st_out.stdout).lines() {
                let mut cols = line.split('\t');
                if let (Some(st), Some(p)) = (cols.next(), cols.next()) {
                    let ch = st.trim().chars().next().unwrap_or('M').to_ascii_uppercase();
                    status_by_path.insert(p.trim().to_string(), ch.to_string());
                }
            }
        }
    }

    let (num_out, num_ev) = run_git(
        repo_path,
        &["diff", "--numstat", "--no-renames", &base_oid, &head_oid],
    )?;
    if !num_out.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git diff --numstat {base_oid} {head_oid}"),
            exit_code: num_ev.exit_code,
            stderr: String::from_utf8_lossy(&num_out.stderr).trim().to_string(),
        });
    }

    let mut files = Vec::new();
    let mut total_additions = 0usize;
    let mut total_deletions = 0usize;
    for line in String::from_utf8_lossy(&num_out.stdout).lines() {
        if line.trim().is_empty() {
            continue;
        }
        let mut cols = line.split('\t');
        let Some(add_s) = cols.next() else { continue };
        let Some(del_s) = cols.next() else { continue };
        let Some(path_s) = cols.next() else { continue };
        let additions = add_s.trim().parse::<usize>().unwrap_or(0);
        let deletions = del_s.trim().parse::<usize>().unwrap_or(0);
        let path = path_s.trim().to_string();
        let status = status_by_path.get(&path).cloned().unwrap_or_else(|| "M".to_string());
        total_additions += additions;
        total_deletions += deletions;
        files.push(CommitChangedFile {
            path,
            status,
            additions,
            deletions,
        });
    }

    Ok(Some(BranchNetSummary {
        base_ref,
        base_oid,
        head_oid,
        commit_count,
        files,
        total_additions,
        total_deletions,
    }))
}

pub fn diff_range_file(
    repo_path: &Path,
    base_oid: &str,
    head_oid: &str,
    file_path: &str,
) -> Result<(FileDiff, GitCommandEvent), GitCliError> {
    let (output, event) = run_git(
        repo_path,
        &["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--unified=4", base_oid, head_oid, "--", file_path],
    )?;
    if !output.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git diff {base_oid} {head_oid} -- {file_path}"),
            exit_code: event.exit_code,
            stderr: String::from_utf8_lossy(&output.stderr).trim().to_string(),
        });
    }
    let raw = String::from_utf8_lossy(&output.stdout);
    let diff = parse_unified_diff(file_path, &raw, false);
    Ok((diff, event))
}

/// Windows limits a command line to 32k characters, so long path lists travel through stdin.
fn run_git_for_paths(
    repo_path: &Path,
    command: &[&str],
    paths: &[String],
) -> Result<(Output, GitCommandEvent), GitCliError> {
    let mut args = command.to_vec();
    if paths.iter().map(|p| p.len() + 3).sum::<usize>() > 8_000 {
        args.extend(["--pathspec-from-file=-", "--pathspec-file-nul"]);
        return run_git_with_stdin(repo_path, &args, paths.join("\0").as_bytes());
    }
    args.push("--");
    args.extend(paths.iter().map(String::as_str));
    run_git(repo_path, &args)
}

fn has_commits(repo_path: &Path) -> bool {
    run_git(repo_path, &["rev-parse", "--verify", "--quiet", "HEAD"])
        .is_ok_and(|(o, _)| o.status.success())
}

pub fn stage_files(repo_path: &Path, paths: &[String]) -> Result<MutationResult, GitCliError> {
    if paths.is_empty() {
        return stage_all(repo_path);
    }
    let (out, ev) = run_git_for_paths(repo_path, &["add"], paths)?;
    ensure_success(out, ev, &format!("Staged {} file(s)", paths.len()))
}

pub fn unstage_files(repo_path: &Path, paths: &[String]) -> Result<MutationResult, GitCliError> {
    if paths.is_empty() {
        return unstage_all(repo_path);
    }
    // Before the first commit there is no HEAD to restore from. In every other case `rm --cached`
    // would stage a deletion, so it must never be used as a generic fallback.
    let command: &[&str] = if has_commits(repo_path) {
        &["restore", "--staged"]
    } else {
        &["rm", "--cached", "-r", "-f"]
    };
    let (out, ev) = run_git_for_paths(repo_path, command, paths)?;
    ensure_success(out, ev, &format!("Unstaged {} file(s)", paths.len()))
}

pub fn stage_all(repo_path: &Path) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["add", "-A"])?;
    ensure_success(out, ev, "Staged all changes")
}

pub fn unstage_all(repo_path: &Path) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["reset"])?;
    ensure_success(out, ev, "Unstaged all changes")
}

pub fn discard_file(
    repo_path: &Path,
    file_path: &str,
    is_untracked: bool,
) -> Result<MutationResult, GitCliError> {
    if is_untracked {
        let (out, ev) = run_git(repo_path, &["clean", "-f", "-d", "--", file_path])?;
        ensure_success(out, ev, &format!("Removed untracked {file_path}"))
    } else {
        let (out, ev) = run_git(repo_path, &["checkout", "--", file_path])?;
        ensure_success(out, ev, &format!("Discarded changes in {file_path}"))
    }
}

pub fn apply_patch_to_index(
    repo_path: &Path,
    patch_text: &str,
    reverse: bool,
) -> Result<MutationResult, GitCliError> {
    if patch_text.contains('\u{FFFD}') {
        // The diff was decoded lossily; applying it would write replacement characters into the index.
        return Err(GitCliError::CommandFailed {
            command: "git apply --cached".to_string(),
            exit_code: 1,
            stderr: "This file is not UTF-8 text, so parts of it cannot be staged safely. Stage the whole file instead.".to_string(),
        });
    }
    let mut args = vec!["apply", "--cached", "--unidiff-zero", "--whitespace=nowarn"];
    if reverse {
        args.push("--reverse");
    }
    args.push("-");
    let (out, ev) = run_git_with_stdin(repo_path, &args, patch_text.as_bytes())?;
    let label = if reverse {
        "Unstaged partial patch"
    } else {
        "Staged partial patch"
    };
    ensure_success(out, ev, label)
}

pub fn create_commit(
    repo_path: &Path,
    summary: &str,
    body: Option<&str>,
    amend: bool,
) -> Result<MutationResult, GitCliError> {
    let message = match body.map(str::trim).filter(|b| !b.is_empty()) {
        Some(b) => format!("{}\n\n{b}\n", summary.trim()),
        None => format!("{}\n", summary.trim()),
    };
    let args: Vec<&str> = if amend {
        vec!["commit", "--amend", "-F", "-"]
    } else {
        vec!["commit", "-F", "-"]
    };
    let (out, ev) = run_git_with_stdin(repo_path, &args, message.as_bytes())?;
    let label = if amend { "Amended commit" } else { "Committed" };
    ensure_success(out, ev, label)
}

pub fn checkout_branch(repo_path: &Path, branch_name: &str) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["checkout", branch_name, "--"])?;
    ensure_success(out, ev, &format!("Checked out {branch_name}"))
}

pub fn create_branch(
    repo_path: &Path,
    name: &str,
    start_point: Option<&str>,
    checkout: bool,
) -> Result<MutationResult, GitCliError> {
    let mut args = if checkout {
        vec!["checkout", "-b", name]
    } else {
        vec!["branch", name]
    };
    if let Some(sp) = start_point.map(str::trim).filter(|s| !s.is_empty()) {
        args.push(sp);
    }
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, &format!("Created branch {name}"))
}

pub fn delete_branch(
    repo_path: &Path,
    name: &str,
    force: bool,
) -> Result<MutationResult, GitCliError> {
    let flag = if force { "-D" } else { "-d" };
    let (out, ev) = run_git(repo_path, &["branch", flag, name])?;
    ensure_success(out, ev, &format!("Deleted branch {name}"))
}

pub fn merge_branch(repo_path: &Path, source_ref: &str) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["merge", source_ref])?;
    ensure_success(out, ev, &format!("Merged {source_ref}"))
}

pub fn cherry_pick_commit(repo_path: &Path, oid: &str) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["cherry-pick", oid])?;
    ensure_success(out, ev, &format!("Cherry-picked {}", &oid[..oid.len().min(7)]))
}

pub fn revert_commit(repo_path: &Path, oid: &str) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["revert", "--no-edit", oid])?;
    ensure_success(out, ev, &format!("Reverted {}", &oid[..oid.len().min(7)]))
}

pub fn create_tag(
    repo_path: &Path,
    name: &str,
    target_oid: Option<&str>,
    message: Option<&str>,
) -> Result<MutationResult, GitCliError> {
    let mut args: Vec<&str> = Vec::new();
    let msg_clean = message.map(str::trim).filter(|m| !m.is_empty());
    if let Some(m) = msg_clean {
        args.extend(["tag", "-a", name, "-m", m]);
    } else {
        args.extend(["tag", name]);
    }
    if let Some(target) = target_oid.map(str::trim).filter(|t| !t.is_empty()) {
        args.push(target);
    }
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, &format!("Created tag {name}"))
}

pub fn delete_tag(repo_path: &Path, name: &str) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["tag", "-d", name])?;
    ensure_success(out, ev, &format!("Deleted tag {name}"))
}

pub fn fetch_remote(
    repo_path: &Path,
    remote: Option<&str>,
) -> Result<MutationResult, GitCliError> {
    let args: Vec<&str> = match remote.map(str::trim).filter(|r| !r.is_empty()) {
        Some(r) => vec!["fetch", "--prune", r],
        None => vec!["fetch", "--all", "--prune"],
    };
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, "Fetched remotes")
}

pub fn pull_current(repo_path: &Path, rebase: bool) -> Result<MutationResult, GitCliError> {
    let args: Vec<&str> = if rebase {
        vec!["pull", "--rebase"]
    } else {
        vec!["pull"]
    };
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, if rebase { "Pulled (rebase)" } else { "Pulled" })
}

fn git_line(repo_path: &Path, args: &[&str]) -> Option<String> {
    let (out, _) = run_git(repo_path, args).ok()?;
    let line = String::from_utf8_lossy(&out.stdout).trim().to_string();
    (out.status.success() && !line.is_empty()).then_some(line)
}

/// Remote and branch to publish to when the current branch does not track anything yet.
fn publish_target(repo_path: &Path) -> Option<(String, String)> {
    let branch = git_line(repo_path, &["symbolic-ref", "--short", "HEAD"])?;
    if read_git_config_value(repo_path, &format!("branch.{branch}.merge")).is_some() {
        return None;
    }
    let remotes = git_line(repo_path, &["remote"])?;
    let remotes: Vec<&str> = remotes.lines().map(str::trim).collect();
    let configured = read_git_config_value(repo_path, &format!("branch.{branch}.pushRemote"))
        .or_else(|| read_git_config_value(repo_path, "remote.pushDefault"));
    let remote = match configured {
        Some(name) => name,
        None if remotes.contains(&"origin") => "origin".to_string(),
        None if remotes.len() == 1 => remotes[0].to_string(),
        None => return None,
    };
    Some((remote, branch))
}

pub fn push_current(
    repo_path: &Path,
    force_with_lease: bool,
) -> Result<MutationResult, GitCliError> {
    let mut args = vec!["push"];
    if force_with_lease {
        args.push("--force-with-lease");
    }
    // A new branch has no upstream yet: publish it and start tracking, instead of failing.
    let publish = publish_target(repo_path);
    if let Some((remote, branch)) = &publish {
        args.extend(["--set-upstream", remote, branch]);
    }
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(
        out,
        ev,
        if force_with_lease {
            "Pushed (--force-with-lease)"
        } else {
            "Pushed"
        },
    )
}

pub fn list_stashes(repo_path: &Path) -> Result<(Vec<StashEntry>, GitCommandEvent), GitCliError> {
    let (out, ev) = run_git(repo_path, &["stash", "list", "--format=%gd%x09%H%x09%gs"])?;
    if !out.status.success() {
        return Ok((Vec::new(), ev));
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let mut entries = Vec::new();
    for (index, line) in text.lines().enumerate() {
        let mut parts = line.splitn(3, '\t');
        let Some(reference) = parts.next() else { continue };
        let Some(oid) = parts.next() else { continue };
        let message = parts.next().unwrap_or("").to_string();
        entries.push(StashEntry {
            index,
            reference: reference.trim().to_string(),
            message,
            oid: oid.trim().to_string(),
        });
    }
    Ok((entries, ev))
}

pub fn create_stash(
    repo_path: &Path,
    message: Option<&str>,
    include_untracked: bool,
) -> Result<MutationResult, GitCliError> {
    let mut args = vec!["stash", "push"];
    if include_untracked {
        args.push("-u");
    }
    if let Some(msg) = message.map(str::trim).filter(|m| !m.is_empty()) {
        args.push("-m");
        args.push(msg);
    }
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, "Created stash")
}

pub fn apply_stash(
    repo_path: &Path,
    stash_ref: &str,
    pop: bool,
) -> Result<MutationResult, GitCliError> {
    let sub = if pop { "pop" } else { "apply" };
    let (out, ev) = run_git(repo_path, &["stash", sub, stash_ref])?;
    ensure_success(out, ev, &format!("{sub} {stash_ref}"))
}

pub fn drop_stash(repo_path: &Path, stash_ref: &str) -> Result<MutationResult, GitCliError> {
    let (out, ev) = run_git(repo_path, &["stash", "drop", stash_ref])?;
    ensure_success(out, ev, &format!("Dropped {stash_ref}"))
}

pub fn clone_repository(url: &str, destination: &Path) -> Result<MutationResult, GitCliError> {
    let parent = destination
        .parent()
        .filter(|p| p.exists())
        .unwrap_or_else(|| Path::new("."));
    let dest_str = destination.display().to_string();
    let (out, ev) = run_git(parent, &["clone", "--", url, &dest_str])?;
    ensure_success(out, ev, &format!("Cloned to {dest_str}"))
}

pub fn init_repository(path: &Path) -> Result<MutationResult, GitCliError> {
    if !path.exists() {
        std::fs::create_dir_all(path).map_err(|source| GitCliError::Spawn {
            program: "mkdir".to_string(),
            source,
        })?;
    }
    let (out, ev) = run_git(path, &["init", "-b", "main"])?;
    ensure_success(out, ev, &format!("Initialized {}", path.display()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_temp_dir(name: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("gcosmos_cli_test_{name}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn redacts_url_credentials_and_auth_headers() {
        assert_eq!(
            redact_arg("https://alice:supersecret@github.com/org/repo.git"),
            "https://alice:***@github.com/org/repo.git"
        );
        assert_eq!(
            redact_arg("Authorization: Bearer ghp_123456"),
            "[REDACTED_AUTH_HEADER]"
        );
        assert_eq!(redact_arg("--porcelain=v2"), "--porcelain=v2");
    }

    #[test]
    fn parses_windows_and_unix_git_versions() {
        assert_eq!(parse_git_version("git version 2.39.1.windows.1"), Some((2, 39, 1)));
        assert_eq!(parse_git_version("git version 2.47.0"), Some((2, 47, 0)));
        assert_eq!(parse_git_version("git version 2.34"), Some((2, 34, 0)));
    }

    #[test]
    fn dry_run_merge_tree_detects_clean_and_conflicting_merges() {
        let dir = make_temp_dir("merge_tree");
        run_git(&dir, &["init", "-b", "main"]).unwrap();
        run_git(&dir, &["config", "user.name", "gCosmos Test"]).unwrap();
        run_git(&dir, &["config", "user.email", "test@gcosmos.dev"]).unwrap();

        fs::write(dir.join("app.txt"), "line 1\nline 2\n").unwrap();
        run_git(&dir, &["add", "app.txt"]).unwrap();
        run_git(&dir, &["commit", "-m", "initial"]).unwrap();

        // Clean branch adding a separate file
        run_git(&dir, &["checkout", "-b", "feat/clean"]).unwrap();
        fs::write(dir.join("clean.txt"), "hello\n").unwrap();
        run_git(&dir, &["add", "clean.txt"]).unwrap();
        run_git(&dir, &["commit", "-m", "add clean file"]).unwrap();

        // Conflicting branch modifying app.txt
        run_git(&dir, &["checkout", "main"]).unwrap();
        fs::write(dir.join("app.txt"), "line 1 from main\nline 2\n").unwrap();
        run_git(&dir, &["add", "app.txt"]).unwrap();
        run_git(&dir, &["commit", "-m", "main edit"]).unwrap();

        run_git(&dir, &["checkout", "-b", "feat/conflict", "HEAD~1"]).unwrap();
        fs::write(dir.join("app.txt"), "line 1 from feature\nline 2\n").unwrap();
        run_git(&dir, &["add", "app.txt"]).unwrap();
        run_git(&dir, &["commit", "-m", "feature edit"]).unwrap();

        let (clean_preview, _) = dry_run_merge_tree(&dir, "main", "feat/clean").unwrap();
        assert!(matches!(clean_preview.outcome, DryRunOutcome::CleanMerge { .. }));

        let (conflict_preview, _) = dry_run_merge_tree(&dir, "main", "feat/conflict").unwrap();
        match conflict_preview.outcome {
            DryRunOutcome::Conflicts { conflicted_paths, .. } => {
                assert!(conflicted_paths.iter().any(|p| p == "app.txt"));
            }
            other => panic!("expected conflict preview, got {other:?}"),
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn partial_hunk_line_staging_commit_branch_and_stash_workflow() {
        let dir = make_temp_dir("phase1_phase2");
        init_repository(&dir).unwrap();
        run_git(&dir, &["config", "user.name", "gCosmos Test"]).unwrap();
        run_git(&dir, &["config", "user.email", "test@gcosmos.dev"]).unwrap();

        fs::write(dir.join("code.txt"), "line1\nline2\nline3\n").unwrap();
        stage_files(&dir, &["code.txt".to_string()]).unwrap();
        create_commit(&dir, "initial commit", None, false).unwrap();

        // Modify two lines in working tree
        fs::write(dir.join("code.txt"), "line1\nline2_mod\nline3\nline4_add\n").unwrap();
        let (diff, _) = diff_working_file(&dir, "code.txt", false, false).unwrap();
        assert_eq!(diff.hunks.len(), 1);

        // Stage only the added line4_add (leave line2_mod unstaged!)
        let add_idx = diff.hunks[0]
            .lines
            .iter()
            .position(|l| l.kind == gcosmos_core::DiffLineKind::Added && l.content.contains("line4_add"))
            .unwrap();
        let partial_patch =
            gcosmos_diff::build_line_selection_patch(&diff, 0, &[add_idx], false).unwrap();
        apply_patch_to_index(&dir, &partial_patch, false).unwrap();

        let (staged_diff, _) = diff_working_file(&dir, "code.txt", true, false).unwrap();
        assert_eq!(staged_diff.additions, 1);
        assert_eq!(staged_diff.deletions, 0);

        // Commit staged partial line, then amend
        create_commit(&dir, "partial line commit", Some("body text"), false).unwrap();
        create_commit(&dir, "amended partial commit", None, true).unwrap();

        // Verify commit detail
        let (head_out, _) = run_git(&dir, &["rev-parse", "HEAD"]).unwrap();
        let head_oid = String::from_utf8_lossy(&head_out.stdout).trim().to_string();
        let (detail, _) = read_commit_detail(&dir, &head_oid).unwrap();
        assert_eq!(detail.commit.summary, "amended partial commit");
        assert_eq!(detail.files.len(), 1);

        // Branch & Stash operations
        create_branch(&dir, "feat/test", None, true).unwrap();
        create_stash(&dir, Some("wip stash"), false).unwrap();
        let (stashes, _) = list_stashes(&dir).unwrap();
        assert_eq!(stashes.len(), 1);
        apply_stash(&dir, "stash@{0}", true).unwrap();

        let _ = fs::remove_dir_all(&dir);
    }

    fn make_repo(name: &str) -> std::path::PathBuf {
        let dir = make_temp_dir(name);
        init_repository(&dir).unwrap();
        for (k, v) in [
            ("user.name", "gCosmos Test"),
            ("user.email", "test@gcosmos.dev"),
            ("core.autocrlf", "false"),
        ] {
            run_git(&dir, &["config", k, v]).unwrap();
        }
        dir
    }

    fn commit_file(dir: &Path, path: &str, text: &str, msg: &str) {
        fs::write(dir.join(path), text).unwrap();
        stage_files(dir, &[path.to_string()]).unwrap();
        create_commit(dir, msg, None, false).unwrap();
    }

    fn index_text(dir: &Path, path: &str) -> String {
        let (out, _) = run_git(dir, &["show", &format!(":{path}")]).unwrap();
        String::from_utf8_lossy(&out.stdout).into_owned()
    }

    #[test]
    fn discarding_a_bracketed_path_leaves_the_lookalike_file_alone() {
        let dir = make_repo("literal");
        commit_file(&dir, "[id].tsx", "one\n", "a");
        commit_file(&dir, "i.tsx", "two\n", "b");
        fs::write(dir.join("[id].tsx"), "changed\n").unwrap();
        fs::write(dir.join("i.tsx"), "precious\n").unwrap();
        discard_file(&dir, "[id].tsx", false).unwrap();
        assert_eq!(fs::read_to_string(dir.join("[id].tsx")).unwrap(), "one\n");
        assert_eq!(fs::read_to_string(dir.join("i.tsx")).unwrap(), "precious\n");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn partial_staging_respects_a_missing_final_newline() {
        let dir = make_repo("nonl");
        commit_file(&dir, "f.txt", "a\nb", "base");
        fs::write(dir.join("f.txt"), "a\nB").unwrap();
        let (diff, _) = diff_working_file(&dir, "f.txt", false, false).unwrap();
        let patch = gcosmos_diff::build_hunk_patch(&diff, 0).unwrap();
        apply_patch_to_index(&dir, &patch, false).unwrap();
        assert_eq!(index_text(&dir, "f.txt"), "a\nB");

        // Staging only the appended line has to give the old last line a newline.
        run_git(&dir, &["reset", "--hard"]).unwrap();
        fs::write(dir.join("f.txt"), "a\nb\nc").unwrap();
        let (diff, _) = diff_working_file(&dir, "f.txt", false, false).unwrap();
        let idx = diff.hunks[0].lines.iter().position(|l| l.content == "c").unwrap();
        let patch = gcosmos_diff::build_line_selection_patch(&diff, 0, &[idx], false).unwrap();
        apply_patch_to_index(&dir, &patch, false).unwrap();
        assert_eq!(index_text(&dir, "f.txt"), "a\nb\nc");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn partially_unstages_new_files_and_stages_deletions_and_empty_files() {
        let dir = make_repo("newfile");
        commit_file(&dir, "gone.txt", "1\n2\n3\n", "base");
        commit_file(&dir, "empty.txt", "", "empty");

        fs::write(dir.join("new file.txt"), "x\ny\nz\n").unwrap();
        stage_files(&dir, &["new file.txt".to_string()]).unwrap();
        let (diff, _) = diff_working_file(&dir, "new file.txt", true, false).unwrap();
        let patch = gcosmos_diff::build_line_selection_patch(&diff, 0, &[1], true).unwrap();
        apply_patch_to_index(&dir, &patch, true).unwrap();
        assert_eq!(index_text(&dir, "new file.txt"), "x\nz\n");
        let (diff, _) = diff_working_file(&dir, "new file.txt", true, false).unwrap();
        let patch = gcosmos_diff::build_hunk_patch(&diff, 0).unwrap();
        apply_patch_to_index(&dir, &patch, true).unwrap();
        let (ls, _) = run_git(&dir, &["ls-files"]).unwrap();
        assert!(!String::from_utf8_lossy(&ls.stdout).contains("new file"));

        fs::remove_file(dir.join("gone.txt")).unwrap();
        let (diff, _) = diff_working_file(&dir, "gone.txt", false, false).unwrap();
        let patch = gcosmos_diff::build_line_selection_patch(&diff, 0, &[1], false).unwrap();
        apply_patch_to_index(&dir, &patch, false).unwrap();
        assert_eq!(index_text(&dir, "gone.txt"), "1\n3\n");

        fs::write(dir.join("empty.txt"), "now\n").unwrap();
        let (diff, _) = diff_working_file(&dir, "empty.txt", false, false).unwrap();
        let patch = gcosmos_diff::build_hunk_patch(&diff, 0).unwrap();
        apply_patch_to_index(&dir, &patch, false).unwrap();
        assert_eq!(index_text(&dir, "empty.txt"), "now\n");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn commit_detail_reports_real_paths_for_renames_merges_and_unicode() {
        let dir = make_repo("detail");
        fs::create_dir_all(dir.join("src")).unwrap();
        commit_file(&dir, "src/old.txt", "1\n2\n3\n4\n5\n", "base");
        run_git(&dir, &["mv", "src/old.txt", "src/new.txt"]).unwrap();
        fs::write(dir.join("caf\u{e9}.txt"), "x\n").unwrap();
        stage_all(&dir).unwrap();
        create_commit(&dir, "rename", None, false).unwrap();
        let (detail, _) = read_commit_detail(&dir, "HEAD").unwrap();
        let seen: Vec<(&str, &str)> = detail
            .files
            .iter()
            .map(|f| (f.path.as_str(), f.status.as_str()))
            .collect();
        assert!(seen.contains(&("src/new.txt", "renamed")), "{seen:?}");
        assert!(seen.contains(&("caf\u{e9}.txt", "added")), "{seen:?}");

        create_branch(&dir, "side", None, true).unwrap();
        commit_file(&dir, "side.txt", "s\n", "side");
        checkout_branch(&dir, "main").unwrap();
        commit_file(&dir, "main.txt", "m\n", "main");
        merge_branch(&dir, "side").unwrap();
        let (merge, _) = read_commit_detail(&dir, "HEAD").unwrap();
        assert_eq!(merge.files.len(), 1);
        assert_eq!(merge.files[0].path, "side.txt");
        let (diff, _) = diff_commit_file(&dir, "HEAD", "side.txt", false).unwrap();
        assert_eq!(diff.additions, 1);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn push_publishes_new_branches_and_checkout_prefers_branches_over_files() {
        let dir = make_repo("publish");
        let remote = make_temp_dir("publish_remote");
        run_git(&remote, &["init", "--bare"]).unwrap();
        commit_file(&dir, "docs", "file named like the branch\n", "base");
        run_git(&dir, &["remote", "add", "origin", &remote.display().to_string()]).unwrap();
        create_branch(&dir, "docs", None, false).unwrap();
        checkout_branch(&dir, "docs").unwrap();
        push_current(&dir, false).unwrap();
        assert_eq!(
            read_git_config_value(&dir, "branch.docs.merge").as_deref(),
            Some("refs/heads/docs")
        );
        commit_file(&dir, "more.txt", "1\n", "second");
        push_current(&dir, false).unwrap();

        // A branch that only exists on the remote can still be checked out by name.
        checkout_branch(&dir, "main").unwrap();
        delete_branch(&dir, "docs", true).unwrap();
        checkout_branch(&dir, "docs").unwrap();
        assert!(dir.join("more.txt").exists());
        let _ = fs::remove_dir_all(&dir);
        let _ = fs::remove_dir_all(&remote);
    }

    #[test]
    fn stages_long_path_lists_and_lists_untracked_folders() {
        let dir = make_repo("many");
        let folder = "a-rather-long-folder-name-to-fill-the-command-line";
        fs::create_dir_all(dir.join(folder)).unwrap();
        let paths: Vec<String> = (0..700).map(|i| format!("{folder}/file-{i:04}.txt")).collect();
        for p in &paths {
            fs::write(dir.join(p), "x\n").unwrap();
        }
        let (diff, _) = diff_working_file(&dir, folder, false, true).unwrap();
        assert!(diff.hunks[0].header.contains("700"));
        stage_files(&dir, &paths).unwrap();
        // No commit exists yet, so this also covers unstaging before the first commit.
        unstage_files(&dir, &paths[..600]).unwrap();
        let (ls, _) = run_git(&dir, &["ls-files"]).unwrap();
        assert_eq!(String::from_utf8_lossy(&ls.stdout).lines().count(), 100);
        let _ = fs::remove_dir_all(&dir);
    }
}
