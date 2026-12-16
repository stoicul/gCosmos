use std::collections::{BTreeMap, HashMap};
use std::path::Path;
use std::time::Duration;

use gcosmos_core::{
    BisectState, BlameLine, BloatObject, FileHistoryEntry, ForgePullRequest, GitCommandEvent,
    IgnoreRuleMatch, MutationResult, PickaxeHit,
};

use crate::{ensure_success, run_git, run_program_with_timeout, GitCliError};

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

pub fn fetch_forge_prs(
    repo_path: &Path,
) -> Result<(Vec<ForgePullRequest>, GitCommandEvent), GitCliError> {
    let timeout = Duration::from_secs(5);
    if let Ok((out, ev)) = run_program_with_timeout(
        "gh",
        repo_path,
        &[
            "pr",
            "list",
            "--limit",
            "15",
            "--json",
            "number,title,state,headRefName,author,url,statusCheckRollup",
        ],
        timeout,
    ) {
        if out.status.success() {
            if let Ok(arr) = serde_json::from_slice::<Vec<serde_json::Value>>(&out.stdout) {
                let prs = arr
                    .into_iter()
                    .map(|v| {
                        let checks_state = v
                            .get("statusCheckRollup")
                            .and_then(|c| c.as_array())
                            .and_then(|arr| arr.first())
                            .and_then(|item| item.get("conclusion").or_else(|| item.get("state")))
                            .and_then(|s| s.as_str())
                            .unwrap_or("none")
                            .to_string();
                        ForgePullRequest {
                            number: v.get("number").and_then(|n| n.as_u64()).unwrap_or(0),
                            title: v.get("title").and_then(|s| s.as_str()).unwrap_or("").to_string(),
                            state: v.get("state").and_then(|s| s.as_str()).unwrap_or("OPEN").to_string(),
                            head_ref: v.get("headRefName").and_then(|s| s.as_str()).unwrap_or("").to_string(),
                            author: v
                                .get("author")
                                .and_then(|a| a.get("login"))
                                .and_then(|s| s.as_str())
                                .unwrap_or("")
                                .to_string(),
                            url: v.get("url").and_then(|s| s.as_str()).unwrap_or("").to_string(),
                            checks_state,
                        }
                    })
                    .collect();
                return Ok((prs, ev));
            }
        }
    }

    let (_, ev) = run_git(repo_path, &["remote", "-v"])?;
    Ok((Vec::new(), ev))
}

pub fn batch_fetch_repos(repo_paths: &[String]) -> Vec<(String, bool, String)> {
    repo_paths
        .iter()
        .map(|p| {
            let path = Path::new(p);
            match run_program_with_timeout("git", path, &["fetch", "--all", "--prune"], Duration::from_secs(15)) {
                Ok((out, _)) if out.status.success() => (p.clone(), true, "Fetched".to_string()),
                Ok((out, _)) => (
                    p.clone(),
                    false,
                    String::from_utf8_lossy(&out.stderr).trim().to_string(),
                ),
                Err(e) => (p.clone(), false, e.to_string()),
            }
        })
        .collect()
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
}
