use std::path::Path;

use gcosmos_core::{CheckSeverity, DoctorCheck, DoctorReport};
use gcosmos_git_cli::{detect_forge_clis, detect_git_info, read_git_config_value};
use gcosmos_git_read::read_repo_summary;

pub fn run_doctor(repo_path: Option<&Path>) -> DoctorReport {
    let mut checks = Vec::new();
    let config_cwd = repo_path
        .filter(|p| p.exists())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| std::env::current_dir().unwrap_or_else(|_| Path::new(".").to_path_buf()));

    let (git_path, git_version, supports_merge_tree, supports_update_refs) = match detect_git_info() {
        Ok(info) => {
            let sev = if info.supports_merge_tree {
                CheckSeverity::Ok
            } else {
                CheckSeverity::Warn
            };
            let suggestion = if info.supports_merge_tree {
                None
            } else {
                Some("Upgrade Git to >= 2.38 to enable Live Dry-Run Ghost Previews and `--update-refs` stacked rebases.".to_string())
            };
            checks.push(DoctorCheck {
                id: "git-version".to_string(),
                title: "Git Binary & Modern Features".to_string(),
                severity: sev,
                summary: info.raw_version.clone(),
                detail: format!(
                    "merge-tree --write-tree: {} · rebase --update-refs: {}",
                    if info.supports_merge_tree { "supported" } else { "unavailable (< 2.38)" },
                    if info.supports_update_refs { "supported" } else { "unavailable (< 2.38)" }
                ),
                suggestion,
            });
            (
                Some(info.executable),
                Some(info.raw_version),
                info.supports_merge_tree,
                info.supports_update_refs,
            )
        }
        Err(err) => {
            checks.push(DoctorCheck {
                id: "git-version".to_string(),
                title: "Git Binary & Modern Features".to_string(),
                severity: CheckSeverity::Error,
                summary: "Git executable not found in PATH".to_string(),
                detail: err.to_string(),
                suggestion: Some("Install Git for Windows / Git >= 2.38 and ensure `git` is on PATH.".to_string()),
            });
            (None, None, false, false)
        }
    };

    // Identity check
    let user_name = read_git_config_value(&config_cwd, "user.name");
    let user_email = read_git_config_value(&config_cwd, "user.email");
    match (&user_name, &user_email) {
        (Some(name), Some(email)) => checks.push(DoctorCheck {
            id: "git-identity".to_string(),
            title: "Author Identity".to_string(),
            severity: CheckSeverity::Ok,
            summary: format!("{name} <{email}>"),
            detail: "Git author name and email are configured.".to_string(),
            suggestion: None,
        }),
        _ => checks.push(DoctorCheck {
            id: "git-identity".to_string(),
            title: "Author Identity".to_string(),
            severity: CheckSeverity::Warn,
            summary: "Missing user.name or user.email".to_string(),
            detail: format!("user.name={user_name:?}, user.email={user_email:?}"),
            suggestion: Some("Configure `git config --global user.name` and `user.email` before committing.".to_string()),
        }),
    }

    // Windows long paths check
    #[cfg(windows)]
    {
        let longpaths = read_git_config_value(&config_cwd, "core.longpaths");
        let enabled = longpaths.as_deref() == Some("true");
        checks.push(DoctorCheck {
            id: "windows-longpaths".to_string(),
            title: "Windows Long Paths (core.longpaths)".to_string(),
            severity: if enabled { CheckSeverity::Ok } else { CheckSeverity::Warn },
            summary: if enabled {
                "Enabled (core.longpaths = true)".to_string()
            } else {
                "Disabled or unset".to_string()
            },
            detail: "Deep monorepo paths over 260 characters can fail checkout/status on Windows unless core.longpaths=true.".to_string(),
            suggestion: if enabled {
                None
            } else {
                Some("Run `git config --global core.longpaths true` to avoid MAX_PATH errors.".to_string())
            },
        });
    }

    // Line endings info
    let autocrlf = read_git_config_value(&config_cwd, "core.autocrlf").unwrap_or_else(|| "unset".to_string());
    checks.push(DoctorCheck {
        id: "line-endings".to_string(),
        title: "Line Ending Policy (core.autocrlf)".to_string(),
        severity: CheckSeverity::Info,
        summary: format!("core.autocrlf = {autocrlf}"),
        detail: "Ensure `.gitattributes` defines explicit EOL rules so cross-OS diffs never show phantom line-ending changes.".to_string(),
        suggestion: None,
    });

    // Commit signing check
    let gpgsign = read_git_config_value(&config_cwd, "commit.gpgsign").unwrap_or_else(|| "false".to_string());
    let gpg_format = read_git_config_value(&config_cwd, "gpg.format").unwrap_or_else(|| "openpgp".to_string());
    checks.push(DoctorCheck {
        id: "commit-signing".to_string(),
        title: "Commit Signing".to_string(),
        severity: CheckSeverity::Info,
        summary: format!("commit.gpgsign = {gpgsign} (format: {gpg_format})"),
        detail: "gCosmos delegates signing directly to your configured Git binary, SSH agent, or GPG suite.".to_string(),
        suggestion: None,
    });

    // Forge CLIs (gh / glab)
    let forge_clis = detect_forge_clis();
    let installed_summary: Vec<String> = forge_clis
        .iter()
        .map(|f| {
            if f.installed {
                format!(
                    "{}: installed ({})",
                    f.name,
                    if f.authenticated { "authenticated" } else { "not logged in" }
                )
            } else {
                format!("{}: not found", f.name)
            }
        })
        .collect();
    checks.push(DoctorCheck {
        id: "forge-clis".to_string(),
        title: "Forge CLI Auto-Reuse (gh / glab)".to_string(),
        severity: CheckSeverity::Info,
        summary: installed_summary.join(" · "),
        detail: "When installed and authenticated, gCosmos can reuse `gh` / `glab` sessions for opt-in PR & CI badges without separate logins.".to_string(),
        suggestion: None,
    });

    // Optional repository health & stale index.lock check
    if let Some(path) = repo_path {
        match read_repo_summary(path) {
            Ok(summary) => {
                checks.push(DoctorCheck {
                    id: "repo-health".to_string(),
                    title: format!("Repository: {}", summary.repo_name),
                    severity: if summary.has_index_lock {
                        CheckSeverity::Warn
                    } else {
                        CheckSeverity::Ok
                    },
                    summary: if summary.has_index_lock {
                        "Stale `.git/index.lock` detected".to_string()
                    } else {
                        format!(
                            "Healthy · HEAD: {} · {} dirty files",
                            summary.head_ref.as_deref().unwrap_or("detached"),
                            summary.dirty_count
                        )
                    },
                    detail: format!("Git dir: {}", summary.git_dir),
                    suggestion: if summary.has_index_lock {
                        Some("Verify no `git` process is currently running before removing `.git/index.lock`.".to_string())
                    } else {
                        None
                    },
                });
            }
            Err(err) => {
                checks.push(DoctorCheck {
                    id: "repo-health".to_string(),
                    title: "Repository Inspection".to_string(),
                    severity: CheckSeverity::Error,
                    summary: format!("Unable to open {}", path.display()),
                    detail: err.to_string(),
                    suggestion: Some("Select a valid Git repository folder containing a `.git` directory.".to_string()),
                });
            }
        }
    }

    DoctorReport {
        git_path,
        git_version,
        supports_merge_tree,
        supports_update_refs,
        forge_clis,
        checks,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn doctor_returns_non_empty_report() {
        let report = run_doctor(None);
        assert!(report.checks.iter().any(|c| c.id == "git-version"));
        assert!(report.checks.iter().any(|c| c.id == "forge-clis"));
    }
}
