import { invoke } from "@tauri-apps/api/core";
import type {
  DoctorReport,
  DryRunResponse,
  RepoObservatoryPayload,
  RepoSummary,
} from "./types";

export async function runGitDoctor(repoPath?: string): Promise<DoctorReport> {
  return invoke<DoctorReport>("run_git_doctor", {
    repoPath: repoPath ?? null,
  });
}

export async function openRepoObservatory(
  repoPath: string,
  commitLimit = 250
): Promise<RepoObservatoryPayload> {
  return invoke<RepoObservatoryPayload>("open_repo_observatory", {
    repoPath,
    commitLimit,
  });
}

export async function dryRunMerge(
  repoPath: string,
  baseRef: string,
  headRef: string
): Promise<DryRunResponse> {
  return invoke<DryRunResponse>("dry_run_merge", {
    repoPath,
    baseRef,
    headRef,
  });
}

export async function scanWorkspaceRepos(rootPath: string): Promise<RepoSummary[]> {
  return invoke<RepoSummary[]>("scan_workspace_repos", { rootPath });
}
