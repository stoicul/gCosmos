pub mod phase4;
pub mod phase5;
pub mod phase6;

pub use phase4::*;
pub use phase5::*;
pub use phase6::*;

use std::io::{Read, Write};
use std::path::Path;
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

use chrono::Utc;
use gcosmos_core::{
    BranchNetSummary, CommitChangedFile, CommitDetail, CommitNode, DryRunOutcome, DryRunPreview,
    FileDiff, ForgeCliStatus, GitCommandEvent, MutationResult, StashEntry,
};
use gcosmos_diff::{parse_unified_diff, synthesize_untracked_file_diff};
use thiserror::Error;

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

static EVENT_COUNTER: AtomicU64 = AtomicU64::new(1);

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

fn configure_command(cmd: &mut Command) {
    #[cfg(windows)]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    // Never prompt interactively on stdin inside desktop background subprocesses.
    cmd.env("GIT_TERMINAL_PROMPT", "0");
}

/// Redacts embedded credentials in URLs (e.g. `https://user:secret@host` -> `https://user:***@host`)
/// and sensitive bearer/token headers before logging into the Command Transparency Tape.
pub fn redact_arg(arg: &str) -> String {
    if let Some(scheme_idx) = arg.find("://") {
        let after_scheme = &arg[scheme_idx + 3..];
        if let Some(at_idx) = after_scheme.find('@') {
            let authority = &after_scheme[..at_idx];
            if let Some(colon_idx) = authority.find(':') {
                let user = &authority[..colon_idx];
                let prefix = &arg[..scheme_idx + 3];
                let rest = &after_scheme[at_idx..];
                return format!("{prefix}{user}:***{rest}");
            }
        }
    }

    let lower = arg.to_ascii_lowercase();
    if lower.starts_with("authorization:") || lower.contains("bearer ") {
        return "[REDACTED_AUTH_HEADER]".to_string();
    }

    arg.to_string()
}

fn truncate_preview(bytes: &[u8], max_chars: usize) -> String {
    let text = String::from_utf8_lossy(bytes);
    let trimmed = text.trim();
    if trimmed.chars().count() <= max_chars {
        trimmed.to_string()
    } else {
        let mut out: String = trimmed.chars().take(max_chars).collect();
        out.push_str("...");
        out
    }
}

/// Executes a program strictly with an explicit argument array (`argv[]`), bounded by `timeout`.
pub fn run_program_with_timeout(
    program: &str,
    cwd: &Path,
    args: &[&str],
    timeout: Duration,
) -> Result<(Output, GitCommandEvent), GitCliError> {
    let started = Instant::now();
    let mut cmd = Command::new(program);
    cmd.args(args)
        .current_dir(cwd)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    configure_command(&mut cmd);

    let mut child = cmd.spawn().map_err(|source| GitCliError::Spawn {
        program: program.to_string(),
        source,
    })?;

    let stdout_pipe = child.stdout.take();
    let stderr_pipe = child.stderr.take();
    let out_handle = std::thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(mut r) = stdout_pipe {
            let _ = r.read_to_end(&mut buf);
        }
        buf
    });
    let err_handle = std::thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(mut r) = stderr_pipe {
            let _ = r.read_to_end(&mut buf);
        }
        buf
    });

    let mut timed_out = false;
    let status = loop {
        match child.try_wait() {
            Ok(Some(st)) => break st,
            Ok(None) => {
                if started.elapsed() >= timeout {
                    timed_out = true;
                    let _ = child.kill();
                    break child.wait().map_err(|source| GitCliError::Spawn {
                        program: program.to_string(),
                        source,
                    })?;
                }
                std::thread::sleep(Duration::from_millis(15));
            }
            Err(source) => {
                return Err(GitCliError::Spawn {
                    program: program.to_string(),
                    source,
                });
            }
        }
    };

    let stdout = out_handle.join().unwrap_or_default();
    let mut stderr = err_handle.join().unwrap_or_default();
    if timed_out {
        stderr.extend_from_slice(b"\n[gCosmos] Process timed out.");
    }

    let output = Output {
        status,
        stdout,
        stderr,
    };

    let duration_ms = started.elapsed().as_millis() as u64;
    let exit_code = if timed_out {
        -1
    } else {
        output.status.code().unwrap_or(-1)
    };
    let id_num = EVENT_COUNTER.fetch_add(1, Ordering::Relaxed);

    let event = GitCommandEvent {
        id: format!("cmd-{id_num}"),
        program: program.to_string(),
        args_redacted: args.iter().map(|a| redact_arg(a)).collect(),
        cwd: cwd.display().to_string(),
        duration_ms,
        exit_code,
        stdout_preview: truncate_preview(&output.stdout, 400),
        stderr_preview: truncate_preview(&output.stderr, 400),
        timestamp_utc: Utc::now().to_rfc3339(),
    };

    Ok((output, event))
}

/// Executes a program strictly with an explicit argument array (`argv[]`), never through a shell.
pub fn run_program(program: &str, cwd: &Path, args: &[&str]) -> Result<(Output, GitCommandEvent), GitCliError> {
    run_program_with_timeout(program, cwd, args, Duration::from_secs(30))
}

pub fn run_git(cwd: &Path, args: &[&str]) -> Result<(Output, GitCommandEvent), GitCliError> {
    run_program("git", cwd, args)
}

/// Executes `git` with explicit `argv[]` and writes `stdin_bytes` safely to stdin.
pub fn run_git_with_stdin(
    cwd: &Path,
    args: &[&str],
    stdin_bytes: &[u8],
) -> Result<(Output, GitCommandEvent), GitCliError> {
    let started = Instant::now();
    let mut cmd = Command::new("git");
    cmd.args(args)
        .current_dir(cwd)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    configure_command(&mut cmd);

    let mut child = cmd.spawn().map_err(|source| GitCliError::Spawn {
        program: "git".to_string(),
        source,
    })?;

    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(stdin_bytes);
    }

    let output = child.wait_with_output().map_err(|source| GitCliError::Spawn {
        program: "git".to_string(),
        source,
    })?;

    let duration_ms = started.elapsed().as_millis() as u64;
    let exit_code = output.status.code().unwrap_or(-1);
    let id_num = EVENT_COUNTER.fetch_add(1, Ordering::Relaxed);

    let event = GitCommandEvent {
        id: format!("cmd-{id_num}"),
        program: "git".to_string(),
        args_redacted: args.iter().map(|a| redact_arg(a)).collect(),
        cwd: cwd.display().to_string(),
        duration_ms,
        exit_code,
        stdout_preview: truncate_preview(&output.stdout, 400),
        stderr_preview: truncate_preview(&output.stderr, 400),
        timestamp_utc: Utc::now().to_rfc3339(),
    };

    Ok((output, event))
}

fn ensure_success(
    output: Output,
    event: GitCommandEvent,
    action_label: &str,
) -> Result<MutationResult, GitCliError> {
    if output.status.success() {
        let stdout_trim = String::from_utf8_lossy(&output.stdout).trim().to_string();
        let stderr_trim = String::from_utf8_lossy(&output.stderr).trim().to_string();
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
        let stderr_trim = String::from_utf8_lossy(&output.stderr).trim().to_string();
        let stdout_trim = String::from_utf8_lossy(&output.stdout).trim().to_string();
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

pub fn diff_working_file(
    repo_path: &Path,
    file_path: &str,
    staged: bool,
    is_untracked: bool,
) -> Result<(FileDiff, GitCommandEvent), GitCliError> {
    if is_untracked && !staged {
        let started = Instant::now();
        let full_path = repo_path.join(file_path);
        let bytes = std::fs::read(&full_path).unwrap_or_default();
        let diff = synthesize_untracked_file_diff(file_path, &bytes);
        let id_num = EVENT_COUNTER.fetch_add(1, Ordering::Relaxed);
        let event = GitCommandEvent {
            id: format!("cmd-{id_num}"),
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
        vec!["diff", "--cached", "--no-color", "--unified=3", "--", file_path]
    } else {
        vec!["diff", "--no-color", "--unified=3", "--", file_path]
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
    let (mut output, mut event) = run_git(
        repo_path,
        &["show", "--numstat", format_arg, oid],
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

        let mut files = Vec::new();
        for line in files_part.lines() {
            let trimmed = line.trim();
            if trimmed.is_empty() {
                continue;
            }
            let mut cols = line.split('\t');
            let Some(add_s) = cols.next() else { continue };
            let Some(del_s) = cols.next() else { continue };
            let Some(path_s) = cols.next() else { continue };
            let additions = add_s.trim().parse::<usize>().unwrap_or(0);
            let deletions = del_s.trim().parse::<usize>().unwrap_or(0);
            let status = if add_s.trim() == "-" && del_s.trim() == "-" {
                "binary".to_string()
            } else {
                "modified".to_string()
            };
            files.push(CommitChangedFile {
                path: path_s.trim().to_string(),
                status,
                additions,
                deletions,
            });
        }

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
    let (mut commit, mut body, mut files) = parse_show_detail(oid, &text);

    if files.is_empty() && commit.parents.len() > 1 {
        if let Ok((merge_out, merge_ev)) = run_git(
            repo_path,
            &["show", "-m", "--first-parent", "--numstat", format_arg, oid],
        ) {
            if merge_out.status.success() {
                let merge_text = String::from_utf8_lossy(&merge_out.stdout);
                let (m_commit, m_body, m_files) = parse_show_detail(oid, &merge_text);
                if !m_files.is_empty() {
                    commit = m_commit;
                    body = m_body;
                    files = m_files;
                    output = merge_out;
                    event = merge_ev;
                }
            }
        }
    }
    let _ = output;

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
    let mut args = vec!["show", "--format=", "--no-color"];
    if full_context {
        args.push("--unified=999999");
    } else {
        args.push("--unified=3");
    }
    args.push(oid);
    args.push("--");
    args.push(file_path);

    let (mut output, mut event) = run_git(repo_path, &args)?;
    if !output.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git show {oid} -- {file_path}"),
            exit_code: event.exit_code,
            stderr: String::from_utf8_lossy(&output.stderr).trim().to_string(),
        });
    }

    if full_context && String::from_utf8_lossy(&output.stdout).trim().is_empty() {
        let (merge_out, merge_ev) = run_git(
            repo_path,
            &[
                "show",
                "-m",
                "--first-parent",
                "--format=",
                "--no-color",
                "--unified=999999",
                oid,
                "--",
                file_path,
            ],
        )?;
        if merge_out.status.success() && !String::from_utf8_lossy(&merge_out.stdout).trim().is_empty()
        {
            output = merge_out;
            event = merge_ev;
        }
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
        &["diff", "--no-color", "--unified=4", base_oid, head_oid, "--", file_path],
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

pub fn stage_files(repo_path: &Path, paths: &[String]) -> Result<MutationResult, GitCliError> {
    if paths.is_empty() {
        return stage_all(repo_path);
    }
    let mut args = vec!["add", "--"];
    for p in paths {
        args.push(p.as_str());
    }
    let (out, ev) = run_git(repo_path, &args)?;
    ensure_success(out, ev, &format!("Staged {} file(s)", paths.len()))
}

pub fn unstage_files(repo_path: &Path, paths: &[String]) -> Result<MutationResult, GitCliError> {
    if paths.is_empty() {
        return unstage_all(repo_path);
    }
    let mut args = vec!["restore", "--staged", "--"];
    for p in paths {
        args.push(p.as_str());
    }
    let (out, ev) = run_git(repo_path, &args)?;
    if out.status.success() {
        return ensure_success(out, ev, &format!("Unstaged {} file(s)", paths.len()));
    }
    // Fallback for unborn HEAD (before initial commit)
    let mut rm_args = vec!["rm", "--cached", "--"];
    for p in paths {
        rm_args.push(p.as_str());
    }
    let (rm_out, rm_ev) = run_git(repo_path, &rm_args)?;
    ensure_success(rm_out, rm_ev, &format!("Unstaged {} file(s)", paths.len()))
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
    let args: Vec<&str> = if reverse {
        vec!["apply", "--cached", "--unidiff-zero", "--reverse", "-"]
    } else {
        vec!["apply", "--cached", "--unidiff-zero", "-"]
    };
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
    let (out, ev) = run_git(repo_path, &["checkout", branch_name])?;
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

pub fn push_current(
    repo_path: &Path,
    force_with_lease: bool,
) -> Result<MutationResult, GitCliError> {
    let args: Vec<&str> = if force_with_lease {
        vec!["push", "--force-with-lease"]
    } else {
        vec!["push"]
    };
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
    let (out, ev) = run_git(parent, &["clone", url, &dest_str])?;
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
}
