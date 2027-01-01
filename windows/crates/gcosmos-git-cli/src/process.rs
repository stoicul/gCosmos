//! Bounded, non-interactive child process execution shared by every gCosmos crate.

use std::ffi::OsStr;
use std::io::{Read, Write};
use std::path::Path;
use std::process::{Child, Command, Output, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

use chrono::Utc;
use gcosmos_core::GitCommandEvent;

use crate::GitCliError;

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// Read-only Git commands should answer quickly; anything slower is almost certainly stuck.
const QUERY_TIMEOUT: Duration = Duration::from_secs(60);
/// Network transfers, hooks and working tree rewrites may legitimately take minutes on large repositories.
const LONG_TIMEOUT: Duration = Duration::from_secs(30 * 60);

static EVENT_COUNTER: AtomicU64 = AtomicU64::new(1);

pub(crate) fn next_event_id() -> String {
    format!("cmd-{}", EVENT_COUNTER.fetch_add(1, Ordering::Relaxed))
}

/// Settings gCosmos relies on when parsing Git output. They are passed through the environment
/// so the Command Transparency Tape keeps showing the plain command the user could run themselves.
const GIT_CONFIG_OVERRIDES: [(&str, &str); 5] = [
    ("core.quotePath", "false"),
    ("color.ui", "false"),
    ("diff.noprefix", "false"),
    ("diff.mnemonicPrefix", "false"),
    ("log.showSignature", "false"),
];

/// Commands whose arguments after `--` are file paths. Without literal pathspecs, a file called
/// `[id].tsx` is treated as a pattern and can match (and discard!) a different file.
fn takes_literal_paths(args: &[&str]) -> bool {
    let is_path_command = args.first().is_some_and(|sub| {
        matches!(
            *sub,
            "add" | "restore" | "rm" | "clean" | "checkout" | "diff" | "reset" | "show" | "log" | "ls-files"
        )
    });
    is_path_command
        && args
            .iter()
            .any(|a| *a == "--" || a.starts_with("--pathspec-from-file"))
}

fn configure_command(cmd: &mut Command, program: &str, args: &[&str]) {
    #[cfg(windows)]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    // Never prompt interactively on stdin inside desktop background subprocesses.
    cmd.env("GIT_TERMINAL_PROMPT", "0");
    if program != "git" {
        return;
    }
    // Never open an editor nobody can see (`rebase --continue`, `cherry-pick --continue`, ...).
    cmd.env("GIT_EDITOR", ":").env("GIT_MERGE_AUTOEDIT", "no");
    // Background status polling must not fight the user's own Git commands for `index.lock`.
    cmd.env("GIT_OPTIONAL_LOCKS", "0");

    let inherited: usize = std::env::var("GIT_CONFIG_COUNT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(0);
    for (offset, (key, value)) in GIT_CONFIG_OVERRIDES.iter().enumerate() {
        let idx = inherited + offset;
        cmd.env(format!("GIT_CONFIG_KEY_{idx}"), key)
            .env(format!("GIT_CONFIG_VALUE_{idx}"), value);
    }
    cmd.env(
        "GIT_CONFIG_COUNT",
        (inherited + GIT_CONFIG_OVERRIDES.len()).to_string(),
    );

    if takes_literal_paths(args) {
        cmd.env("GIT_LITERAL_PATHSPECS", "1");
    }
}

pub(crate) fn git_timeout(args: &[&str]) -> Duration {
    let mut rest = args;
    while let ["-c", _, tail @ ..] = rest {
        rest = tail;
    }
    match rest.first().copied().unwrap_or("") {
        "clone" | "fetch" | "pull" | "push" | "commit" | "merge" | "rebase" | "cherry-pick"
        | "revert" | "checkout" | "restore" | "reset" | "read-tree" | "clean" | "add" | "stash"
        | "worktree" | "submodule" | "lfs" | "bisect" | "rev-list" | "cat-file" | "log" => LONG_TIMEOUT,
        _ => QUERY_TIMEOUT,
    }
}

fn redact_url_credentials(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(scheme_idx) = rest.find("://") {
        let (before, after) = rest.split_at(scheme_idx + 3);
        out.push_str(before);
        let authority_end = after
            .find(|c: char| matches!(c, '/' | '?' | '#' | '\'' | '"') || c.is_whitespace())
            .unwrap_or(after.len());
        let authority = &after[..authority_end];
        if let Some(at_idx) = authority.rfind('@') {
            let userinfo = &authority[..at_idx];
            let scheme_is_ssh = before.ends_with("ssh://");
            match userinfo.split_once(':') {
                Some((user, _)) => {
                    out.push_str(user);
                    out.push_str(":***");
                }
                // `https://TOKEN@host` carries the secret in the user position; `ssh://git@host` does not.
                None if scheme_is_ssh || userinfo == "git" => out.push_str(userinfo),
                None => out.push_str("***"),
            }
            out.push_str(&authority[at_idx..]);
        } else {
            out.push_str(authority);
        }
        rest = &after[authority_end..];
    }
    out.push_str(rest);
    out
}

/// Redacts embedded credentials in URLs (e.g. `https://user:secret@host` -> `https://user:***@host`)
/// and sensitive bearer/token headers before logging into the Command Transparency Tape.
pub fn redact_arg(arg: &str) -> String {
    let lower = arg.to_ascii_lowercase();
    if lower.starts_with("authorization:") || lower.contains("bearer ") {
        return "[REDACTED_AUTH_HEADER]".to_string();
    }
    redact_url_credentials(arg)
}

/// Readable, credential-free text of a process stream for error messages and results.
pub(crate) fn clean_output(bytes: &[u8]) -> String {
    redact_url_credentials(String::from_utf8_lossy(bytes).trim())
}

fn truncate_preview(bytes: &[u8], max_chars: usize) -> String {
    // Only look at the head of the stream: outputs can be many megabytes.
    let head = &bytes[..bytes.len().min(max_chars * 8)];
    let cleaned = clean_output(head);
    if head.len() == bytes.len() && cleaned.chars().count() <= max_chars {
        return cleaned;
    }
    let mut out: String = cleaned.chars().take(max_chars).collect();
    out.push_str("...");
    out
}

/// Ends a timed-out process including helpers such as `git-remote-https`. Killing only the parent
/// would leave the helpers holding our output pipes open and block the reader threads forever.
fn kill_process_tree(child: &mut Child) {
    #[cfg(windows)]
    {
        let _ = Command::new("taskkill")
            .args(["/T", "/F", "/PID", &child.id().to_string()])
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    let _ = child.kill();
}

fn read_all(pipe: Option<impl Read + Send + 'static>) -> std::thread::JoinHandle<Vec<u8>> {
    std::thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(mut r) = pipe {
            let _ = r.read_to_end(&mut buf);
        }
        buf
    })
}

/// Executes a program strictly with an explicit argument array (`argv[]`), never through a shell.
pub fn run_process(
    program: &str,
    cwd: &Path,
    args: &[&str],
    timeout: Duration,
    stdin_bytes: Option<&[u8]>,
    extra_env: &[(&str, &OsStr)],
) -> Result<(Output, GitCommandEvent), GitCliError> {
    let started = Instant::now();
    let spawn_err = |source| GitCliError::Spawn {
        program: program.to_string(),
        source,
    };

    let mut cmd = Command::new(program);
    cmd.args(args)
        .current_dir(cwd)
        .stdin(if stdin_bytes.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    configure_command(&mut cmd, program, args);
    for (key, value) in extra_env {
        cmd.env(key, value);
    }

    let mut child = cmd.spawn().map_err(spawn_err)?;
    let out_handle = read_all(child.stdout.take());
    let err_handle = read_all(child.stderr.take());
    // Feed stdin from its own thread: a child that answers while still reading would otherwise
    // fill its stdout pipe and deadlock against us.
    let in_handle = stdin_bytes.and_then(|bytes| {
        let mut pipe = child.stdin.take()?;
        let owned = bytes.to_vec();
        Some(std::thread::spawn(move || {
            let _ = pipe.write_all(&owned);
        }))
    });

    let mut timed_out = false;
    let mut poll = Duration::from_millis(1);
    let status = loop {
        if let Some(st) = child.try_wait().map_err(spawn_err)? {
            break st;
        }
        if started.elapsed() >= timeout {
            timed_out = true;
            kill_process_tree(&mut child);
            break child.wait().map_err(spawn_err)?;
        }
        std::thread::sleep(poll);
        poll = (poll * 2).min(Duration::from_millis(15));
    };

    if let Some(handle) = in_handle {
        let _ = handle.join();
    }
    let stdout = out_handle.join().unwrap_or_default();
    let mut stderr = err_handle.join().unwrap_or_default();
    if timed_out {
        stderr.extend_from_slice(
            format!("\n[gCosmos] Stopped after {} s without finishing.", timeout.as_secs()).as_bytes(),
        );
    }

    let event = GitCommandEvent {
        id: next_event_id(),
        program: program.to_string(),
        args_redacted: args.iter().map(|a| redact_arg(a)).collect(),
        cwd: cwd.display().to_string(),
        duration_ms: started.elapsed().as_millis() as u64,
        exit_code: if timed_out {
            -1
        } else {
            status.code().unwrap_or(-1)
        },
        stdout_preview: truncate_preview(&stdout, 400),
        stderr_preview: truncate_preview(&stderr, 400),
        timestamp_utc: Utc::now().to_rfc3339(),
    };

    Ok((
        Output {
            status,
            stdout,
            stderr,
        },
        event,
    ))
}

pub fn run_program_with_timeout(
    program: &str,
    cwd: &Path,
    args: &[&str],
    timeout: Duration,
) -> Result<(Output, GitCommandEvent), GitCliError> {
    run_process(program, cwd, args, timeout, None, &[])
}

pub fn run_program(
    program: &str,
    cwd: &Path,
    args: &[&str],
) -> Result<(Output, GitCommandEvent), GitCliError> {
    run_program_with_timeout(program, cwd, args, QUERY_TIMEOUT)
}

pub fn run_git(cwd: &Path, args: &[&str]) -> Result<(Output, GitCommandEvent), GitCliError> {
    run_process("git", cwd, args, git_timeout(args), None, &[])
}

/// Executes `git` with explicit `argv[]` and writes `stdin_bytes` safely to stdin.
pub fn run_git_with_stdin(
    cwd: &Path,
    args: &[&str],
    stdin_bytes: &[u8],
) -> Result<(Output, GitCommandEvent), GitCliError> {
    run_process("git", cwd, args, git_timeout(args), Some(stdin_bytes), &[])
}

/// Executes `git` against an isolated `GIT_INDEX_FILE` so `.git/index` is never touched.
pub fn run_git_with_index(
    cwd: &Path,
    args: &[&str],
    index_file: &Path,
    stdin_bytes: Option<&[u8]>,
) -> Result<(Output, GitCommandEvent), GitCliError> {
    run_process(
        "git",
        cwd,
        args,
        git_timeout(args),
        stdin_bytes,
        &[("GIT_INDEX_FILE", index_file.as_os_str())],
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn redacts_tokens_everywhere_but_keeps_plain_urls() {
        assert_eq!(redact_arg("https://ghp_abc@github.com/o/r.git"), "https://***@github.com/o/r.git");
        assert_eq!(redact_arg("ssh://git@github.com/o/r.git"), "ssh://git@github.com/o/r.git");
        // An `@` after the host belongs to the path, not to credentials.
        assert_eq!(redact_arg("https://host:8080/pkg/@scope/x"), "https://host:8080/pkg/@scope/x");
        assert_eq!(
            clean_output(b"fatal: unable to access 'https://u:secret@h/x.git/': 403\n"),
            "fatal: unable to access 'https://u:***@h/x.git/': 403"
        );
    }

    #[test]
    fn large_stdin_and_stdout_do_not_deadlock() {
        let cwd = std::env::temp_dir();
        let line = "0000000000000000000000000000000000000001\n";
        let input = line.repeat(60_000);
        // Outside a repository `git hash-object --stdin` still consumes everything.
        let (out, _) = run_git_with_stdin(&cwd, &["hash-object", "--stdin"], input.as_bytes()).unwrap();
        assert!(out.status.success());
        // `stripspace` streams the whole input back out.
        let (echo, _) = run_git_with_stdin(&cwd, &["stripspace"], input.as_bytes()).unwrap();
        assert!(echo.stdout.starts_with(b"0000"));
    }

    #[cfg(windows)]
    #[test]
    fn timeout_stops_the_whole_process_tree() {
        let started = Instant::now();
        let (_, ev) = run_program_with_timeout(
            "cmd",
            &std::env::temp_dir(),
            &["/C", "ping -n 20 127.0.0.1"],
            Duration::from_millis(400),
        )
        .unwrap();
        assert_eq!(ev.exit_code, -1);
        assert!(started.elapsed() < Duration::from_secs(8));
    }
}
