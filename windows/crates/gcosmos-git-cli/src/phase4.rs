use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use gcosmos_core::{
    AbsorbSuggestion, ActiveOperation, ConflictBlameHint, ConflictFileDetail, ConflictSegment,
    GitCommandEvent, MutationResult, RebaseAction, RebasePlanItem,
};
use gcosmos_diff::build_hunk_patch;
use gcosmos_diff::conflicts::{contains_conflict_markers, parse_conflict_segments};

use crate::{
    apply_patch_to_index, diff_working_file, ensure_success, run_git, run_git_with_stdin,
    GitCliError,
};

fn resolve_git_dir(repo_path: &Path) -> Option<PathBuf> {
    let (out, _) = run_git(repo_path, &["rev-parse", "--git-dir"]).ok()?;
    if !out.status.success() {
        return None;
    }
    let raw = String::from_utf8_lossy(&out.stdout).trim().to_string();
    let p = PathBuf::from(raw);
    Some(if p.is_absolute() {
        p
    } else {
        repo_path.join(p)
    })
}

pub fn detect_active_operation(repo_path: &Path) -> ActiveOperation {
    let Some(git_dir) = resolve_git_dir(repo_path) else {
        return ActiveOperation::None;
    };
    // Match Git's own rebase state detection (`rebase-merge/` or `rebase-apply/`).
    // A leftover `REBASE_HEAD` file alone does not mean a rebase is in progress.
    if git_dir.join("rebase-merge").exists() || git_dir.join("rebase-apply").exists() {
        ActiveOperation::Rebase
    } else if git_dir.join("MERGE_HEAD").exists() {
        ActiveOperation::Merge
    } else if git_dir.join("CHERRY_PICK_HEAD").exists() {
        ActiveOperation::CherryPick
    } else if git_dir.join("REVERT_HEAD").exists() {
        ActiveOperation::Revert
    } else {
        ActiveOperation::None
    }
}

pub fn list_conflicted_files(repo_path: &Path) -> Vec<String> {
    let Ok((out, _)) = run_git(repo_path, &["diff", "--name-only", "--diff-filter=U"]) else {
        return Vec::new();
    };
    if !out.status.success() {
        return Vec::new();
    }
    String::from_utf8_lossy(&out.stdout)
        .lines()
        .map(|l| l.trim().to_string())
        .filter(|l| !l.is_empty())
        .collect()
}

fn read_blame_hint(repo_path: &Path, rev: &str, file_path: &str) -> Option<ConflictBlameHint> {
    let (out, _) = run_git(
        repo_path,
        &[
            "log",
            "-n",
            "1",
            "--format=%h%x09%an%x09%cr%x09%s",
            rev,
            "--",
            file_path,
        ],
    )
    .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let line = text.lines().next()?.trim();
    if line.is_empty() {
        return None;
    }
    let mut cols = line.splitn(4, '\t');
    Some(ConflictBlameHint {
        short_oid: cols.next()?.to_string(),
        author: cols.next().unwrap_or("").to_string(),
        relative_time: cols.next().unwrap_or("").to_string(),
        summary: cols.next().unwrap_or("").to_string(),
    })
}

fn try_synthesize_diff3(repo_path: &Path, file_path: &str) -> Option<String> {
    let base_arg = format!(":1:{file_path}");
    let ours_arg = format!(":2:{file_path}");
    let theirs_arg = format!(":3:{file_path}");

    let (base_out, _) = run_git(repo_path, &["show", &base_arg]).ok()?;
    let (ours_out, _) = run_git(repo_path, &["show", &ours_arg]).ok()?;
    let (theirs_out, _) = run_git(repo_path, &["show", &theirs_arg]).ok()?;
    if !base_out.status.success() || !ours_out.status.success() || !theirs_out.status.success() {
        return None;
    }

    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let tmp = std::env::temp_dir();
    let p_base = tmp.join(format!("gcosmos_m_base_{nanos}.tmp"));
    let p_ours = tmp.join(format!("gcosmos_m_ours_{nanos}.tmp"));
    let p_theirs = tmp.join(format!("gcosmos_m_theirs_{nanos}.tmp"));

    let write_ok = fs::write(&p_base, &base_out.stdout).is_ok()
        && fs::write(&p_ours, &ours_out.stdout).is_ok()
        && fs::write(&p_theirs, &theirs_out.stdout).is_ok();

    let result = if write_ok {
        let ours_s = p_ours.display().to_string();
        let base_s = p_base.display().to_string();
        let theirs_s = p_theirs.display().to_string();
        run_git(
            repo_path,
            &[
                "merge-file",
                "--diff3",
                "-L",
                "HEAD (Ours)",
                "-L",
                "Base (Ancestor)",
                "-L",
                "Incoming (Theirs)",
                "-p",
                &ours_s,
                &base_s,
                &theirs_s,
            ],
        )
        .ok()
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).to_string())
    } else {
        None
    };

    let _ = fs::remove_file(&p_base);
    let _ = fs::remove_file(&p_ours);
    let _ = fs::remove_file(&p_theirs);
    result
}

pub fn read_conflict_file_detail(
    repo_path: &Path,
    file_path: &str,
) -> Result<(ConflictFileDetail, GitCommandEvent), GitCliError> {
    let stage_exists = |stage: u8| {
        run_git(repo_path, &["cat-file", "-e", &format!(":{stage}:{file_path}")])
            .is_ok_and(|(o, _)| o.status.success())
    };
    let ours_exists = stage_exists(2);
    let theirs_exists = stage_exists(3);
    let working_text = fs::read(repo_path.join(file_path))
        .ok()
        .filter(|bytes| !bytes.contains(&0))
        .and_then(|bytes| String::from_utf8(bytes).ok());
    let text_resolvable = working_text.is_some() && ours_exists && theirs_exists;
    let working_text = working_text.filter(|_| text_resolvable).unwrap_or_default();
    let diff3_text = if !text_resolvable || working_text.contains("|||||||") {
        working_text
    } else {
        try_synthesize_diff3(repo_path, file_path).unwrap_or(working_text)
    };

    let segments = parse_conflict_segments(&diff3_text);
    let conflict_count = segments
        .iter()
        .filter(|s| matches!(s, ConflictSegment::Conflict { .. }))
        .count();

    let ours_blame = read_blame_hint(repo_path, "HEAD", file_path);
    let theirs_ref = ["MERGE_HEAD", "REBASE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD"]
        .into_iter()
        .find(|r| {
            run_git(repo_path, &["rev-parse", "--verify", r])
                .map(|(o, _)| o.status.success())
                .unwrap_or(false)
        });
    let theirs_blame = theirs_ref.and_then(|r| read_blame_hint(repo_path, r, file_path));

    let (_, event) = run_git(repo_path, &["diff", "--name-only", "--diff-filter=U"])?;

    Ok((
        ConflictFileDetail {
            path: file_path.to_string(),
            segments,
            conflict_count,
            text_resolvable,
            ours_exists,
            theirs_exists,
            ours_blame,
            theirs_blame,
        },
        event,
    ))
}

pub fn save_resolved_conflict(
    repo_path: &Path,
    file_path: &str,
    resolved_content: &str,
) -> Result<MutationResult, GitCliError> {
    if contains_conflict_markers(resolved_content) {
        return Err(GitCliError::CommandFailed {
            command: format!("resolve {file_path}"),
            exit_code: 1,
            stderr: "File still contains unresolved conflict markers (<<<<<<< / ======= / >>>>>>>). Resolve all blocks first.".to_string(),
        });
    }

    // The editor works with `\n`; keep the line endings the file already uses on disk.
    let full_path = repo_path.join(file_path);
    let on_disk = fs::read(&full_path).unwrap_or_default();
    let crlf = on_disk.windows(2).filter(|w| w == b"\r\n").count();
    let newlines = on_disk.iter().filter(|b| **b == b'\n').count();
    let mut content = resolved_content.replace("\r\n", "\n");
    if crlf * 2 > newlines {
        content = content.replace('\n', "\r\n");
    }

    fs::write(&full_path, content.as_bytes()).map_err(|source| {
        GitCliError::Spawn {
            program: format!("write {file_path}"),
            source,
        }
    })?;

    let (out, ev) = run_git(repo_path, &["add", "--", file_path])?;
    ensure_success(out, ev, &format!("Marked {file_path} resolved"))
}

/// Resolves a conflict by taking one side of the whole file. This is the only option for binary
/// files and for files one side deleted.
pub fn resolve_conflict_with_side(
    repo_path: &Path,
    file_path: &str,
    use_theirs: bool,
) -> Result<MutationResult, GitCliError> {
    let (stage, flag, label) = if use_theirs {
        (3, "--theirs", "theirs")
    } else {
        (2, "--ours", "ours")
    };
    let spec = format!(":{stage}:{file_path}");
    let (exists, _) = run_git(repo_path, &["cat-file", "-e", &spec])?;
    if !exists.status.success() {
        let (out, ev) = run_git(repo_path, &["rm", "-f", "--", file_path])?;
        return ensure_success(out, ev, &format!("Resolved {file_path} as deleted ({label})"));
    }
    let (out, ev) = run_git(repo_path, &["checkout", flag, "--", file_path])?;
    if !out.status.success() {
        return ensure_success(out, ev, "Take side");
    }
    let (out, ev) = run_git(repo_path, &["add", "--", file_path])?;
    ensure_success(out, ev, &format!("Resolved {file_path} with {label}"))
}

pub fn continue_active_operation(repo_path: &Path) -> Result<MutationResult, GitCliError> {
    match detect_active_operation(repo_path) {
        ActiveOperation::Merge => {
            let (out, ev) = run_git(repo_path, &["commit", "--no-edit"])?;
            ensure_success(out, ev, "Completed merge")
        }
        ActiveOperation::Rebase => {
            let (out, ev) = run_git_with_stdin(repo_path, &["rebase", "--continue"], b"")?;
            ensure_success(out, ev, "Continued rebase")
        }
        ActiveOperation::CherryPick => {
            let (out, ev) = run_git(repo_path, &["cherry-pick", "--continue"])?;
            ensure_success(out, ev, "Continued cherry-pick")
        }
        ActiveOperation::Revert => {
            let (out, ev) = run_git(repo_path, &["revert", "--continue"])?;
            ensure_success(out, ev, "Continued revert")
        }
        ActiveOperation::None => Err(GitCliError::CommandFailed {
            command: "continue".to_string(),
            exit_code: 1,
            stderr: "No active merge, rebase, cherry-pick, or revert in progress.".to_string(),
        }),
    }
}

pub fn abort_active_operation(repo_path: &Path) -> Result<MutationResult, GitCliError> {
    match detect_active_operation(repo_path) {
        ActiveOperation::Merge => {
            let (out, ev) = run_git(repo_path, &["merge", "--abort"])?;
            ensure_success(out, ev, "Aborted merge")
        }
        ActiveOperation::Rebase => {
            let (out, ev) = run_git(repo_path, &["rebase", "--abort"])?;
            ensure_success(out, ev, "Aborted rebase")
        }
        ActiveOperation::CherryPick => {
            let (out, ev) = run_git(repo_path, &["cherry-pick", "--abort"])?;
            ensure_success(out, ev, "Aborted cherry-pick")
        }
        ActiveOperation::Revert => {
            let (out, ev) = run_git(repo_path, &["revert", "--abort"])?;
            ensure_success(out, ev, "Aborted revert")
        }
        ActiveOperation::None => Err(GitCliError::CommandFailed {
            command: "abort".to_string(),
            exit_code: 1,
            stderr: "No active operation to abort.".to_string(),
        }),
    }
}

// ============================================================================
// Visual Rebase Studio Engine
// ============================================================================

pub fn list_rebase_plan(
    repo_path: &Path,
    onto_ref: &str,
) -> Result<(Vec<RebasePlanItem>, GitCommandEvent), GitCliError> {
    let range = format!("{onto_ref}..HEAD");
    let (out, ev) = run_git(
        repo_path,
        &[
            "log",
            "--reverse",
            "--topo-order",
            "--no-merges",
            "--format=%H%x09%h%x09%an%x09%s",
            &range,
        ],
    )?;
    if !out.status.success() {
        return Err(GitCliError::CommandFailed {
            command: format!("git log {range}"),
            exit_code: ev.exit_code,
            stderr: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    let items = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter(|l| !l.trim().is_empty())
        .filter_map(|line| {
            let mut cols = line.splitn(4, '\t');
            let oid = cols.next()?.trim().to_string();
            let short_oid = cols.next()?.trim().to_string();
            let author_name = cols.next()?.trim().to_string();
            let summary = cols.next().unwrap_or("").trim().to_string();
            Some(RebasePlanItem {
                oid,
                short_oid,
                author_name,
                summary,
                action: RebaseAction::Pick,
                new_message: None,
            })
        })
        .collect();

    Ok((items, ev))
}

pub fn execute_visual_rebase(
    repo_path: &Path,
    onto_ref: &str,
    items: &[RebasePlanItem],
) -> Result<MutationResult, GitCliError> {
    let (st_out, _) = run_git(repo_path, &["status", "--porcelain"])?;
    if !String::from_utf8_lossy(&st_out.stdout).trim().is_empty() {
        return Err(GitCliError::CommandFailed {
            command: "visual-rebase".to_string(),
            exit_code: 1,
            stderr: "Working tree has uncommitted changes. Commit, stash, or park them in a Smart Lane before rebasing.".to_string(),
        });
    }

    // The plan must cover exactly the commits being replaced. If it was loaded for another base or
    // new commits arrived since, running it would silently drop work.
    let (current, _) = list_rebase_plan(repo_path, onto_ref)?;
    let planned: HashSet<&str> = items.iter().map(|i| i.oid.as_str()).collect();
    let expected: HashSet<&str> = current.iter().map(|i| i.oid.as_str()).collect();
    if planned != expected || items.len() != current.len() {
        return Err(GitCliError::CommandFailed {
            command: "visual-rebase".to_string(),
            exit_code: 1,
            stderr: format!(
                "The commits after {onto_ref} are not the ones in this plan. Load the stack again before running it."
            ),
        });
    }

    let (head_out, _) = run_git(repo_path, &["rev-parse", "HEAD"])?;
    let orig_head = String::from_utf8_lossy(&head_out.stdout).trim().to_string();
    let orig_branch = run_git(repo_path, &["symbolic-ref", "--short", "HEAD"])
        .ok()
        .filter(|(o, _)| o.status.success())
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().to_string());

    let replayed = replay_rebase_plan(repo_path, onto_ref, items).and_then(|(applied, last_ev)| {
        let Some(branch) = &orig_branch else {
            return Ok((applied, last_ev));
        };
        let (out, ev) = run_git(repo_path, &["checkout", "-B", branch, "HEAD"])?;
        ensure_success(out, ev, &format!("Update branch {branch}"))
            .map(|done| (applied, done.command_event))
    });

    match replayed {
        Ok((applied, command_event)) => {
            let dropped = items
                .iter()
                .filter(|i| i.action == RebaseAction::Drop)
                .count();
            Ok(MutationResult {
                ok: true,
                summary: format!(
                    "Visual Rebase complete: {applied} resulting commit(s), {dropped} dropped"
                ),
                command_event,
            })
        }
        Err(err) => {
            // All or nothing: the remaining plan only exists in memory, so stopping halfway would
            // strand the user on a detached HEAD. The tree was clean, so resetting loses nothing.
            let conflicted = list_conflicted_files(repo_path);
            let _ = run_git(repo_path, &["reset", "--hard"]);
            let back: Vec<&str> = match &orig_branch {
                Some(branch) => vec!["checkout", "-f", branch, "--"],
                None => vec!["checkout", "-f", "--detach", &orig_head],
            };
            let restored = run_git(repo_path, &back).is_ok_and(|(o, _)| o.status.success());
            let reason = if conflicted.is_empty() {
                err.to_string()
            } else {
                format!("these files conflict in the new order: {}", conflicted.join(", "))
            };
            let outcome = if restored {
                "Nothing was changed; your branch is back where it was.".to_string()
            } else {
                format!("Your original commit is {orig_head}; check it out to get back.")
            };
            Err(GitCliError::CommandFailed {
                command: "visual-rebase".to_string(),
                exit_code: 1,
                stderr: format!("Rebase stopped: {reason}. {outcome}"),
            })
        }
    }
}

fn commit_body(repo_path: &Path, oid: &str) -> String {
    run_git(repo_path, &["log", "-1", "--format=%b", oid])
        .map(|(o, _)| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_default()
}

/// The studio edits only the summary line, so keep the commit's description below it.
fn message_with_body(repo_path: &Path, item: &RebasePlanItem) -> String {
    let edited = item
        .new_message
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&item.summary);
    let body = commit_body(repo_path, &item.oid);
    if edited.contains('\n') || body.is_empty() {
        edited.to_string()
    } else {
        format!("{edited}\n\n{body}")
    }
}

fn pick_commit(repo_path: &Path, oid: &str) -> Result<GitCommandEvent, GitCliError> {
    let (out, ev) = run_git(repo_path, &["cherry-pick", "--allow-empty", oid])?;
    if out.status.success() {
        return Ok(ev);
    }
    // The change may already be part of the new base. Like `git rebase`, skip it then.
    let nothing_left = list_conflicted_files(repo_path).is_empty()
        && run_git(repo_path, &["rev-parse", "--verify", "--quiet", "CHERRY_PICK_HEAD"])
            .is_ok_and(|(o, _)| o.status.success())
        && run_git(repo_path, &["diff", "--cached", "--quiet"])
            .is_ok_and(|(o, _)| o.status.success());
    if nothing_left {
        let (skip_out, skip_ev) = run_git(repo_path, &["cherry-pick", "--skip"])?;
        return ensure_success(skip_out, skip_ev, "Skip empty commit").map(|r| r.command_event);
    }
    ensure_success(out, ev, "Pick commit").map(|r| r.command_event)
}

fn replay_rebase_plan(
    repo_path: &Path,
    onto_ref: &str,
    items: &[RebasePlanItem],
) -> Result<(usize, GitCommandEvent), GitCliError> {
    let head = || -> Result<String, GitCliError> {
        let (o, _) = run_git(repo_path, &["rev-parse", "HEAD"])?;
        Ok(String::from_utf8_lossy(&o.stdout).trim().to_string())
    };
    let amend = |message: &str| -> Result<GitCommandEvent, GitCliError> {
        let (out, ev) = run_git_with_stdin(
            repo_path,
            &["commit", "--amend", "--allow-empty", "-F", "-"],
            format!("{message}\n").as_bytes(),
        )?;
        ensure_success(out, ev, "Amend commit").map(|r| r.command_event)
    };

    let (out, ev) = run_git(repo_path, &["checkout", "--detach", onto_ref])?;
    let mut last_ev = ensure_success(out, ev, "Detach onto rebase base")?.command_event;
    let mut applied = 0usize;

    for item in items {
        // The first kept commit has nothing to fold into, so it is picked as is.
        let folds = applied > 0
            && matches!(item.action, RebaseAction::Fixup | RebaseAction::Squash);
        if item.action == RebaseAction::Drop {
            continue;
        }
        if folds {
            let (msg_out, _) = run_git(repo_path, &["log", "-1", "--format=%B"])?;
            let mut message = String::from_utf8_lossy(&msg_out.stdout).trim().to_string();
            let (out, ev) = run_git(repo_path, &["cherry-pick", "--no-commit", &item.oid])?;
            ensure_success(out, ev, &format!("Fold {}", item.short_oid))?;
            if item.action == RebaseAction::Squash {
                message = format!("{message}\n\n{}", message_with_body(repo_path, item));
            }
            last_ev = amend(&message)?;
            continue;
        }

        let before = head()?;
        last_ev = pick_commit(repo_path, &item.oid)?;
        if head()? == before {
            continue;
        }
        if item.action == RebaseAction::Reword {
            last_ev = amend(&message_with_body(repo_path, item))?;
        }
        applied += 1;
    }

    Ok((applied, last_ev))
}

// ============================================================================
// Visual Smart Hunk Absorb Engine
// ============================================================================

pub fn analyze_smart_absorb(
    repo_path: &Path,
    base_ref: &str,
) -> Result<(Vec<AbsorbSuggestion>, GitCommandEvent), GitCliError> {
    let range = format!("{base_ref}..HEAD");
    let (log_out, ev) = run_git(
        repo_path,
        &["log", "-n", "50", "--format=%H%x09%h%x09%s", &range],
    )?;
    let mut candidates: HashMap<String, (String, String)> = HashMap::new();
    if log_out.status.success() {
        for line in String::from_utf8_lossy(&log_out.stdout).lines() {
            let mut cols = line.splitn(3, '\t');
            if let (Some(oid), Some(short_oid), Some(summary)) =
                (cols.next(), cols.next(), cols.next())
            {
                candidates.insert(
                    oid.trim().to_string(),
                    (short_oid.trim().to_string(), summary.trim().to_string()),
                );
            }
        }
    }

    if candidates.is_empty() {
        return Ok((Vec::new(), ev));
    }

    let (diff_files_out, files_ev) = run_git(repo_path, &["diff", "--name-only"])?;
    let mut suggestions = Vec::new();

    for file_path in String::from_utf8_lossy(&diff_files_out.stdout)
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
    {
        let Ok((file_diff, _)) = diff_working_file(repo_path, file_path, false, false) else {
            continue;
        };

        for hunk in &file_diff.hunks {
            if hunk.old_lines == 0 {
                continue;
            }
            let removed_nos: Vec<u32> = hunk
                .lines
                .iter()
                .filter(|l| l.kind == gcosmos_core::DiffLineKind::Removed)
                .filter_map(|l| l.old_line_no)
                .collect();
            let (start, end) = if let (Some(&min_l), Some(&max_l)) =
                (removed_nos.iter().min(), removed_nos.iter().max())
            {
                (min_l, max_l)
            } else {
                let s = hunk.old_start.max(1);
                (s, s)
            };
            let line_range = format!("{start},{end}");

            let Ok((blame_out, _)) = run_git(
                repo_path,
                &[
                    "blame",
                    "--porcelain",
                    "-L",
                    &line_range,
                    "HEAD",
                    "--",
                    file_path,
                ],
            ) else {
                continue;
            };
            if !blame_out.status.success() {
                continue;
            }

            let mut line_owners: HashSet<String> = HashSet::new();
            for b_line in String::from_utf8_lossy(&blame_out.stdout).lines() {
                if let Some(first_tok) = b_line.split_whitespace().next() {
                    if first_tok.len() == 40
                        && first_tok.chars().all(|c| c.is_ascii_hexdigit())
                    {
                        line_owners.insert(first_tok.to_string());
                    }
                }
            }

            if line_owners.len() == 1 {
                if let Some(owner_oid) = line_owners.into_iter().next() {
                    if let Some((short_oid, summary)) = candidates.get(&owner_oid) {
                        suggestions.push(AbsorbSuggestion {
                            file_path: file_path.to_string(),
                            hunk_index: hunk.index,
                            hunk_header: hunk.header.clone(),
                            target_oid: owner_oid,
                            target_short_oid: short_oid.clone(),
                            target_summary: summary.clone(),
                        });
                    }
                }
            }
        }
    }

    Ok((suggestions, files_ev))
}

pub fn apply_absorb_fixups(
    repo_path: &Path,
    suggestions: &[AbsorbSuggestion],
) -> Result<MutationResult, GitCliError> {
    if suggestions.is_empty() {
        return Err(GitCliError::CommandFailed {
            command: "absorb".to_string(),
            exit_code: 1,
            stderr: "No absorbable hunks provided.".to_string(),
        });
    }

    let mut by_target: BTreeMap<String, Vec<&AbsorbSuggestion>> = BTreeMap::new();
    for s in suggestions {
        by_target.entry(s.target_oid.clone()).or_default().push(s);
    }

    // Cache file diffs before applying any staged fixups so hunk indices stay valid.
    let mut cached_diffs = HashMap::new();
    for s in suggestions {
        if !cached_diffs.contains_key(&s.file_path) {
            let (diff, _) = diff_working_file(repo_path, &s.file_path, false, false)?;
            cached_diffs.insert(s.file_path.clone(), diff);
        }
    }

    let mut created = 0usize;
    let mut last_ev = None;

    for (_target_oid, group) in by_target {
        let target_summary = &group[0].target_summary;
        for item in &group {
            if let Some(diff) = cached_diffs.get(&item.file_path) {
                if let Some(patch) = build_hunk_patch(diff, item.hunk_index) {
                    apply_patch_to_index(repo_path, &patch, false)?;
                }
            }
        }

        let msg = format!("fixup! {target_summary}\n");
        let (out, ev) =
            run_git_with_stdin(repo_path, &["commit", "-F", "-"], msg.as_bytes())?;
        last_ev = Some(ev);
        if !out.status.success() {
            return ensure_success(out, last_ev.unwrap(), "Create absorb fixup commit");
        }
        created += 1;
    }

    Ok(MutationResult {
        ok: true,
        summary: format!("Created {created} absorb fixup! commit(s)"),
        command_event: last_ev.unwrap(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{create_branch, create_commit, stage_files};
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_repo(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("gcosmos_p4_{name}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        run_git(&dir, &["init", "-b", "main"]).unwrap();
        run_git(&dir, &["config", "user.name", "Phase4 Tester"]).unwrap();
        run_git(&dir, &["config", "user.email", "p4@cosmos.dev"]).unwrap();
        dir
    }

    #[test]
    fn block_lego_conflict_resolution_and_merge_continue_workflow() {
        let dir = make_repo("conflict");
        fs::write(dir.join("config.txt"), "port=8080\n").unwrap();
        stage_files(&dir, &["config.txt".to_string()]).unwrap();
        create_commit(&dir, "base config", None, false).unwrap();

        create_branch(&dir, "feat/port", None, true).unwrap();
        fs::write(dir.join("config.txt"), "port=9000\n").unwrap();
        stage_files(&dir, &["config.txt".to_string()]).unwrap();
        create_commit(&dir, "use port 9000", None, false).unwrap();

        run_git(&dir, &["checkout", "main"]).unwrap();
        fs::write(dir.join("config.txt"), "port=7070\n").unwrap();
        stage_files(&dir, &["config.txt".to_string()]).unwrap();
        create_commit(&dir, "use port 7070", None, false).unwrap();

        let _ = run_git(&dir, &["merge", "feat/port"]);
        assert_eq!(detect_active_operation(&dir), ActiveOperation::Merge);
        let conflicted = list_conflicted_files(&dir);
        assert_eq!(conflicted, vec!["config.txt".to_string()]);

        let (detail, _) = read_conflict_file_detail(&dir, "config.txt").unwrap();
        assert_eq!(detail.conflict_count, 1);
        assert!(detail.ours_blame.is_some());
        assert!(detail.theirs_blame.is_some());

        save_resolved_conflict(&dir, "config.txt", "port=9090\n").unwrap();
        continue_active_operation(&dir).unwrap();
        assert_eq!(detect_active_operation(&dir), ActiveOperation::None);

        // Leftover REBASE_HEAD without rebase-merge/ or rebase-apply/ must not falsely report Rebase
        let stale_rebase_head = dir.join(".git/REBASE_HEAD");
        fs::write(&stale_rebase_head, "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef\n").unwrap();
        assert_eq!(detect_active_operation(&dir), ActiveOperation::None);
        let _ = fs::remove_file(&stale_rebase_head);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn visual_rebase_rewords_fixups_and_drops_commits() {
        let dir = make_repo("rebase");
        fs::write(dir.join("f.txt"), "0\n").unwrap();
        stage_files(&dir, &["f.txt".to_string()]).unwrap();
        create_commit(&dir, "root", None, false).unwrap();

        for (i, msg) in [(1, "first"), (2, "wip fix"), (3, "to drop")].iter() {
            fs::write(dir.join("f.txt"), format!("{i}\n")).unwrap();
            stage_files(&dir, &["f.txt".to_string()]).unwrap();
            create_commit(&dir, msg, None, false).unwrap();
        }

        let (mut plan, _) = list_rebase_plan(&dir, "HEAD~3").unwrap();
        assert_eq!(plan.len(), 3);
        plan[0].action = RebaseAction::Reword;
        plan[0].new_message = Some("feat: clean first".to_string());
        plan[1].action = RebaseAction::Fixup;
        plan[2].action = RebaseAction::Drop;

        let res = execute_visual_rebase(&dir, "HEAD~3", &plan).unwrap();
        assert!(res.ok);

        let (log_out, _) = run_git(&dir, &["log", "--format=%s"]).unwrap();
        let messages: Vec<&str> = std::str::from_utf8(&log_out.stdout)
            .unwrap()
            .lines()
            .collect();
        assert_eq!(messages, vec!["feat: clean first", "root"]);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn smart_hunk_absorb_matches_ancestor_commit_and_creates_fixup() {
        let dir = make_repo("absorb");
        fs::write(dir.join("alpha.txt"), "a1\na2\n").unwrap();
        fs::write(dir.join("beta.txt"), "b1\nb2\n").unwrap();
        stage_files(&dir, &["alpha.txt".to_string(), "beta.txt".to_string()]).unwrap();
        create_commit(&dir, "base", None, false).unwrap();

        create_branch(&dir, "feat/stack", None, true).unwrap();
        fs::write(dir.join("alpha.txt"), "a1_feat\na2\n").unwrap();
        stage_files(&dir, &["alpha.txt".to_string()]).unwrap();
        create_commit(&dir, "feat: alpha", None, false).unwrap();

        fs::write(dir.join("beta.txt"), "b1_feat\nb2\n").unwrap();
        stage_files(&dir, &["beta.txt".to_string()]).unwrap();
        create_commit(&dir, "feat: beta", None, false).unwrap();

        // Edit line introduced by "feat: alpha"
        fs::write(dir.join("alpha.txt"), "a1_feat_typo_fixed\na2\n").unwrap();
        let (suggestions, _) = analyze_smart_absorb(&dir, "main").unwrap();
        assert_eq!(suggestions.len(), 1);
        assert_eq!(suggestions[0].target_summary, "feat: alpha");

        let res = apply_absorb_fixups(&dir, &suggestions).unwrap();
        assert!(res.ok);

        let (head_msg, _) = run_git(&dir, &["log", "-1", "--format=%s"]).unwrap();
        assert_eq!(
            String::from_utf8_lossy(&head_msg.stdout).trim(),
            "fixup! feat: alpha"
        );

        let _ = fs::remove_dir_all(&dir);
    }

    fn commit(dir: &Path, path: &str, text: &str, msg: &str, body: Option<&str>) {
        fs::write(dir.join(path), text).unwrap();
        stage_files(dir, &[path.to_string()]).unwrap();
        create_commit(dir, msg, body, false).unwrap();
    }

    fn head_state(dir: &Path) -> (String, String) {
        let read = |args: &[&str]| {
            let (o, _) = run_git(dir, args).unwrap();
            String::from_utf8_lossy(&o.stdout).trim().to_string()
        };
        (read(&["symbolic-ref", "--short", "HEAD"]), read(&["rev-parse", "HEAD"]))
    }

    #[test]
    fn conflicting_or_stale_rebase_plans_leave_the_branch_untouched() {
        let dir = make_repo("rebase_undo");
        commit(&dir, "f.txt", "0\n", "root", None);
        commit(&dir, "f.txt", "1\n", "first", None);
        commit(&dir, "f.txt", "2\n", "second", None);
        let before = head_state(&dir);

        let (mut plan, _) = list_rebase_plan(&dir, "HEAD~2").unwrap();
        plan.swap(0, 1);
        let err = execute_visual_rebase(&dir, "HEAD~2", &plan).unwrap_err().to_string();
        assert!(err.contains("f.txt"), "{err}");
        assert_eq!(head_state(&dir), before);
        assert_eq!(detect_active_operation(&dir), ActiveOperation::None);

        // The base was edited after loading: two planned commits, but only one is being replaced.
        assert!(execute_visual_rebase(&dir, "HEAD~1", &plan).is_err());
        assert_eq!(head_state(&dir), before);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn rebase_keeps_descriptions_and_skips_changes_already_in_the_base() {
        let dir = make_repo("rebase_body");
        commit(&dir, "f.txt", "0\n", "root", None);
        create_branch(&dir, "topic", None, true).unwrap();
        commit(&dir, "same.txt", "same\n", "already upstream", None);
        commit(&dir, "a.txt", "a\n", "add a", Some("Why a matters"));
        commit(&dir, "b.txt", "b\n", "add b", Some("Why b matters"));
        run_git(&dir, &["checkout", "main"]).unwrap();
        commit(&dir, "same.txt", "same\n", "same change on main", None);
        run_git(&dir, &["checkout", "topic"]).unwrap();

        let (mut plan, _) = list_rebase_plan(&dir, "main").unwrap();
        plan[1].action = RebaseAction::Reword;
        plan[1].new_message = Some("add a, reworded".to_string());
        plan[2].action = RebaseAction::Squash;
        execute_visual_rebase(&dir, "main", &plan).unwrap();

        let (log, _) = run_git(&dir, &["log", "--format=%B", "main..topic"]).unwrap();
        let text = String::from_utf8_lossy(&log.stdout).to_string();
        for expected in ["add a, reworded", "Why a matters", "add b", "Why b matters"] {
            assert!(text.contains(expected), "{text}");
        }
        let (n, _) = run_git(&dir, &["rev-list", "--count", "main..topic"]).unwrap();
        assert_eq!(String::from_utf8_lossy(&n.stdout).trim(), "1");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn resolving_keeps_crlf_and_offers_whole_sides_for_deleted_files() {
        let dir = make_repo("sides");
        run_git(&dir, &["config", "core.autocrlf", "false"]).unwrap();
        commit(&dir, "crlf.txt", "a\r\nb\r\n", "base", None);
        commit(&dir, "gone.txt", "1\n", "base 2", None);
        create_branch(&dir, "other", None, true).unwrap();
        commit(&dir, "crlf.txt", "a\r\ntheirs\r\n", "theirs", None);
        commit(&dir, "gone.txt", "2\n", "edit gone", None);
        run_git(&dir, &["checkout", "main"]).unwrap();
        commit(&dir, "crlf.txt", "a\r\nours\r\n", "ours", None);
        run_git(&dir, &["rm", "gone.txt"]).unwrap();
        create_commit(&dir, "delete gone", None, false).unwrap();
        let _ = run_git(&dir, &["merge", "other"]);

        save_resolved_conflict(&dir, "crlf.txt", "a\nboth\n").unwrap();
        assert_eq!(fs::read(dir.join("crlf.txt")).unwrap(), b"a\r\nboth\r\n");

        let (detail, _) = read_conflict_file_detail(&dir, "gone.txt").unwrap();
        assert!(!detail.text_resolvable && !detail.ours_exists && detail.theirs_exists);
        resolve_conflict_with_side(&dir, "gone.txt", false).unwrap();
        assert!(!dir.join("gone.txt").exists());
        assert!(list_conflicted_files(&dir).is_empty());
        continue_active_operation(&dir).unwrap();
        let _ = fs::remove_dir_all(&dir);
    }
}
