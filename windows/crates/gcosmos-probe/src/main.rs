use std::path::PathBuf;
use std::process::ExitCode;
use std::time::Instant;

use clap::{Parser, Subcommand};
use gcosmos_core::{CheckSeverity, ProbeBenchmarkReport};
use gcosmos_diagnostics::run_doctor;
use gcosmos_git_cli::{dry_run_merge_tree, run_git};
use gcosmos_git_read::{read_commits, read_repo_summary, read_working_tree_status};
use gcosmos_graph::layout_commits;

#[derive(Parser)]
#[command(name = "gcosmos-probe", version, about = "gCosmos headless Git diagnostics & benchmark probe")]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Run Git Doctor environment and repository health diagnostics
    Doctor {
        #[arg(long)]
        repo: Option<PathBuf>,
        #[arg(long)]
        json: bool,
    },
    /// Inspect repository summary, working tree, and laid-out Constellation rows
    Inspect {
        #[arg(long)]
        repo: PathBuf,
        #[arg(long, default_value_t = 50)]
        limit: usize,
        #[arg(long)]
        json: bool,
    },
    /// Benchmark embedded gix reads + lane layout against real git CLI subprocesses
    Bench {
        #[arg(long)]
        repo: PathBuf,
        #[arg(long, default_value_t = 500)]
        limit: usize,
        #[arg(long)]
        json: bool,
    },
}

fn main() -> ExitCode {
    let cli = Cli::parse();

    match cli.command {
        Commands::Doctor { repo, json } => {
            let report = run_doctor(repo.as_deref());
            if json {
                println!("{}", serde_json::to_string_pretty(&report).unwrap());
            } else {
                println!("gCosmos Git Doctor");
                println!(
                    "  Git: {} (merge-tree: {}, update-refs: {})",
                    report.git_version.as_deref().unwrap_or("missing"),
                    report.supports_merge_tree,
                    report.supports_update_refs
                );
                for check in &report.checks {
                    let badge = match check.severity {
                        CheckSeverity::Ok => "[OK]  ",
                        CheckSeverity::Warn => "[WARN]",
                        CheckSeverity::Error => "[ERR] ",
                        CheckSeverity::Info => "[INFO]",
                    };
                    println!("  {badge} {}: {}", check.title, check.summary);
                    if let Some(suggestion) = &check.suggestion {
                        println!("         -> {suggestion}");
                    }
                }
            }
            ExitCode::SUCCESS
        }
        Commands::Inspect { repo, limit, json } => {
            let summary = match read_repo_summary(&repo) {
                Ok(s) => s,
                Err(e) => {
                    eprintln!("Error: {e}");
                    return ExitCode::FAILURE;
                }
            };
            let commits = match read_commits(&repo, limit) {
                Ok(c) => c,
                Err(e) => {
                    eprintln!("Error: {e}");
                    return ExitCode::FAILURE;
                }
            };
            let layout = layout_commits(&commits);
            let wt = read_working_tree_status(&repo).unwrap_or_default();

            if json {
                let payload = serde_json::json!({
                    "summary": summary,
                    "layout": layout,
                    "workingTree": wt,
                });
                println!("{}", serde_json::to_string_pretty(&payload).unwrap());
            } else {
                println!(
                    "Repo: {} (HEAD: {} · dirty: {} · branches: {} local / {} remote · max lanes: {})",
                    summary.repo_name,
                    summary.head_ref.as_deref().unwrap_or("detached"),
                    summary.dirty_count,
                    summary.local_branches.len(),
                    summary.remote_branches.len(),
                    layout.max_lanes
                );
                for (idx, row) in layout.rows.iter().take(15).enumerate() {
                    let refs_tag = if row.commit.refs.is_empty() {
                        String::new()
                    } else {
                        format!(" [{}]", row.commit.refs.join(", "))
                    };
                    println!(
                        "  {:>2} L{} {} {} ({}){}",
                        idx,
                        row.lane,
                        row.commit.short_oid,
                        row.commit.summary,
                        row.commit.author_name,
                        refs_tag
                    );
                }
            }
            ExitCode::SUCCESS
        }
        Commands::Bench { repo, limit, json } => {
            let t0 = Instant::now();
            let commits = match read_commits(&repo, limit) {
                Ok(c) => c,
                Err(e) => {
                    eprintln!("Error reading commits via gix: {e}");
                    return ExitCode::FAILURE;
                }
            };
            let gix_walk_ms = t0.elapsed().as_millis() as u64;

            let t1 = Instant::now();
            let layout = layout_commits(&commits);
            let graph_layout_ms = t1.elapsed().as_millis() as u64;

            let limit_arg = format!("-n{limit}");
            let t2 = Instant::now();
            let _ = run_git(&repo, &["log", &limit_arg, "--format=%H|%P|%an|%at|%s"]);
            let cli_log_ms = t2.elapsed().as_millis() as u64;

            let t3 = Instant::now();
            let wt_gix = read_working_tree_status(&repo).unwrap_or_default();
            let gix_status_ms = t3.elapsed().as_millis() as u64;

            let t4 = Instant::now();
            let cli_status = run_git(&repo, &["status", "--porcelain=v2"]);
            let cli_status_ms = t4.elapsed().as_millis() as u64;
            let dirty_files_cli = cli_status
                .map(|(out, _)| String::from_utf8_lossy(&out.stdout).lines().count())
                .unwrap_or(0);

            let merge_tree_ms = dry_run_merge_tree(&repo, "HEAD", "HEAD")
                .ok()
                .map(|(preview, _)| preview.duration_ms);

            let report = ProbeBenchmarkReport {
                repo_path: repo.display().to_string(),
                commit_limit: limit,
                commits_loaded: layout.rows.len(),
                gix_walk_ms,
                graph_layout_ms,
                cli_log_ms,
                gix_status_ms,
                cli_status_ms,
                merge_tree_ms,
                dirty_files_gix: wt_gix.len(),
                dirty_files_cli,
            };

            if json {
                println!("{}", serde_json::to_string_pretty(&report).unwrap());
            } else {
                println!("gCosmos Probe Benchmark ({})", report.repo_path);
                println!("  Commits loaded       : {} (max lanes: {})", report.commits_loaded, layout.max_lanes);
                println!("  gix rev-walk         : {} ms", report.gix_walk_ms);
                println!("  Constellation layout : {} ms", report.graph_layout_ms);
                println!("  git log CLI baseline : {} ms", report.cli_log_ms);
                println!("  gix status           : {} ms ({} items)", report.gix_status_ms, report.dirty_files_gix);
                println!("  git status CLI       : {} ms ({} lines)", report.cli_status_ms, report.dirty_files_cli);
                if let Some(mt) = report.merge_tree_ms {
                    println!("  git merge-tree dryrun: {} ms", mt);
                }
            }
            ExitCode::SUCCESS
        }
    }
}
