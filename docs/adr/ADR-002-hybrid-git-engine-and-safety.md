# ADR-002: Hybrid Git Engine (`gitoxide` + `git2` + Real `git` CLI) & Safety Layer

- **Status:** Accepted
- **Date:** 2026-12-16
- **Related Plan:** [gCosmos Product & Architecture Plan](../gcosmos-product-and-architecture-plan.md)

---

## Context

Desktop Git clients face a classic architectural tension:
- **Spawning `git` CLI for every read query** (status polling, rev-walks, diffing 500 commits, blame lookups) creates process-spawn overhead—especially severe on Windows NTFS—and forces brittle stdout text parsing.
- **Re-implementing every mutation in `libgit2` or pure Rust** inevitably breaks subtle user setups: custom `.git/hooks`, `gpg.format = ssh` (e.g., 1Password signing), `IncludeIf` `.gitconfig` rules, Git Credential Manager, LFS smudge/clean filters, and complex recursive submodules.

---

## Decision

gCosmos adopts a **Hybrid Git Engine** behind a strict trait boundary (`gcosmos-git-read` vs `gcosmos-git-cli`), paired with an **In-Memory Dry-Run Simulator** and a **Git-Native Time Machine Snapshot Layer**:

### 1. Fast Embedded Reads (`gitoxide` / `gix` primary, `git2` fallback)
- Repository discovery, `.git/HEAD` & ref resolution, working-tree status, commit graph traversal, tree-to-tree / working-tree diffing, blob reading, and `.git` object size auditing execute **in-process via Rust (`gix`)**.
- Where `gix` lacks a mature API (e.g., specific blame or index merge-stage edge cases during early milestones), `git2` (`libgit2`) serves as a bounded fallback behind the same read trait—never leaking `git2` types into UI or graph layers.

### 2. Real System `git` CLI for All Mutations & Network Operations
- All state-changing and networked operations (`commit`, `amend`, `add`, `fetch`, `pull`, `push`, `merge`, `rebase`, `cherry-pick`, `revert`, `worktree`, `submodule`, `lfs`, `bisect`, `gc`) invoke the user's real `git` binary asynchronously.
- **Strict Subprocess Safety:**
  - Invoked strictly via explicit `argv[]` arrays (`std::process::Command` / `Process` on macOS)—never via `sh -c` or `cmd /C`.
  - Always passes `--` before user-controlled file paths and `--end-of-options` where supported to neutralize flag-injection via crafted branch or file names.
  - Streams live stdout/stderr and timing directly into the **Live Command Transparency Tape**.
  - Respects user SSH agents, Keychain / Windows Credential Manager, hooks, and GPG/SSH signing natively.

### 3. In-Memory Dry-Run Simulation (`git merge-tree --write-tree`)
- Dragging branches/commits in the Living Constellation triggers debounced, cancellable runs of `git merge-tree --write-tree --messages` (available in Git 2.38+).
- Computes exact fast-forward status, resulting tree OID, and conflicted file paths **entirely in memory** without touching `.git/index` or the user's working tree.

### 4. Visual Time Machine & Smart Staging Lanes (100% Standard Git)
- **Visual Time Machine:** Before destructive or history-rewriting operations (discard hunk/file, `reset --hard`, `rebase`, `amend`, `stash drop`, `branch -D`), gCosmos captures a standard Git commit/tree snapshot of `HEAD` + Index + Working Tree (`git stash create` or `git write-tree` + `git commit-tree`) and records its metadata in `.git/gcosmos/time-machine.jsonl` with pinned local refs under `refs/gcosmos/snapshots/*` (auto-pruned after retention window).
- **Smart Staging Lanes ("Commit Buckets"):** Parallel draft commit buckets use isolated temporary index files (`GIT_INDEX_FILE=.git/gcosmos/lanes/<id>.index`) or deterministic patch sets. `.git/HEAD` and `.git/index` remain 100% standard so terminal commands and IDEs always work normally alongside gCosmos.

---

## Consequences

- **Positive:** Sub-120ms status/graph updates on massive repos, 100% compatibility with every Git feature and corporate auth setup, zero proprietary repo lock-in, and complete command transparency.
- **Negative / Mitigations:**
  - Requires system `git >= 2.38` for `merge-tree --write-tree` and `rebase --update-refs`. *Mitigation:* **Git Doctor** inspects `git --version` at startup and degrades Ghost Previews gracefully on older Git versions with an upgrade hint.
  - Windows Defender / antivirus scanners can briefly lock `.git/index.lock` between fast CLI calls. *Mitigation:* Bounded exponential retry (up to 600ms) plus single-flight mutation queuing per repository.
