use std::io::Read;
use std::path::Path;
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

use chrono::Utc;
use gcosmos_core::{DryRunOutcome, DryRunPreview, ForgeCliStatus, GitCommandEvent};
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
}
