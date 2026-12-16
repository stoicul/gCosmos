# gCosmos — Product Vision, Creative UX & Technical Architecture Plan

**Document:** `docs/gcosmos-product-and-architecture-plan.md`  
**Status:** Approved Baseline Specification · Windows-First Rollout · December 2026  
**Target Platforms:** Windows first (Windows 11 x64 / ARM64) → macOS second via shared Rust core + UniFFI (Apple Silicon & Intel, macOS 13+)  
**Cosmos Suite Siblings:** `LocalCosmos` (`lCosmos` — Ports & Processes) · `tCosmos` (Terminal Manager)

---

## 1. Vision & Cosmos Suite Principles

**gCosmos** is a fast, local-first, intensely visual desktop Git observatory and workbench engineered to make *every* Git workflow effortless, transparent, creatively faster than both the CLI and traditional GUIs, and fearlessly reversible.

> **Core Promise:** *Everything Git — visually obvious, creatively faster than the CLI, fearlessly undoable, 100% standard Git, and fiercely local-first.*

Most Git GUIs merely put buttons in front of Git's 2005 plumbing commands (`add`, `commit`, `rebase`, `stash`). Next-generation tools like GitButler or Jujutsu reinvent the mental model at the cost of breaking standard Git repository conventions or forcing CLI-only workflows. **gCosmos bridges both worlds:** it delivers creative, direct-manipulation visual superpowers *entirely on top of 100% standard `.git` repositories*, so your terminal, CI/CD pipelines, IDE, and teammates never notice anything non-standard.

### 1.1 Product Principles (Aligned with `lCosmos` & `tCosmos`)

1. **100% Standard Git Interoperability:** Never rewrite `.git/HEAD` into a proprietary integration branch or store user code in non-standard formats. Any tool (`git` CLI, VS Code, Xcode, CI) opened in the same folder sees a clean, standard Git repository.
2. **Local-First & Zero Account Gatekeeping:** Works completely offline with zero mandatory sign-ins, zero cloud telemetry, and zero subscription paywalls on local Git operations.
3. **Predict Before Mutating:** Whenever possible, simulate merges, rebases, cherry-picks, and restacks *in memory* before touching the working tree—showing exact topology and conflict previews in real time.
4. **Fearless Undoability:** Every destructive or history-rewriting operation automatically captures an invisible, lightweight pre-operation snapshot (working tree + index + HEAD) so `⌘Z` / `Ctrl+Z` restores everything cleanly.
5. **Radical Command Transparency:** Never operate as an unexplainable black box. Users can inspect the exact `git` commands executed, timings, exit codes, and outputs in real time—and copy any action as a CLI command.
6. **Native Craft & High Performance:** Built for sub-second launch, low idle memory, smooth 60/120fps canvas rendering on 100k+ commit graphs, and true OS integration (macOS vibrancy + menu bar companion; Windows 11 DWM Mica/Acrylic + system tray).
7. **Dual-Input Parity:** Every visual drag-and-drop gesture has an equally fast keyboard shortcut and Command Palette (`⌘K` / `Ctrl+K`) action.

### 1.2 The Cosmos Desktop Suite Identity

| App | Domain | Brand Mark & Accent | Companion Ecosystem Synergy |
| :--- | :--- | :--- | :--- |
| **LocalCosmos (`lCosmos`)** | Ports, Sockets & Processes | Observatory `l` — Dark Navy (`#121726`) + **Emerald-Teal (`#34D399` / `#0D9488`)** | gCosmos detects active dev servers/ports inside worktree folders |
| **tCosmos** | Native Terminal Manager | Observatory `t` — Dark Navy (`#121726`) + **Sky-Cyan (`#38BDF8` / `#2563EB`)** | 1-click *"Open Repo / Worktree in tCosmos"* + shell environment parity |
| **gCosmos** | Visual Git Workbench | Observatory `g` — Dark Navy (`#121726`) + **Solar Coral-Amber (`#FB923C` / `#F97316`)** + **Cosmic Violet (`#A855F7`)** graph nodes | Unified local-first developer observatory across processes, shells, and code history |

---

## 2. Ten Signature Creative Innovations

These ten capabilities differentiate **gCosmos** from Fork, Tower, GitKraken, Sublime Merge, and GitButler by turning slow, error-prone Git chores into fast, visual, spatial workflows.

### Innovation 1: The Living Commit Constellation (Semantic Zoom + Live Dry-Run Ghost Previews)
- **Problem Solved:** Traditional commit graphs either overwhelm you with 50,000 flat rows or blind-execute drag-and-drop merges/rebases that explode into surprise conflicts.
- **Visual & Interaction Design:**
  - **3 Semantic Zoom Orbits:**
    1. *Macro Orbit (Constellation View):* Collapses linear commit chains on merged or long-lived branches into clean **Feature Capsules** (`feat/auth · 14 commits · +620/-140`), showing only branch forks, merges, tags, and active heads.
    2. *Standard Orbit (Rail View):* Smooth Bézier subway rails with crisp lane coloring, avatar/author badges, ahead/behind pills, GPG/SSH verified-signature shields, and CI/PR status dots (when forge bridge is enabled).
    3. *Micro Orbit (Pulse View):* Expands commit nodes inline with mini file-churn heat sparklines (`src/`, `tests/`, `docs/`) and instant commit summary cards.
  - **Live Dry-Run Ghost Preview:** Dragging branch `feature/a` toward `main` (or hovering a cherry-pick / rebase target) triggers an immediate in-memory simulation *before you release the mouse*. A translucent **Ghost Graph** renders the exact resulting commits on the canvas alongside a crisp live pill:
    - Green: `"Clean fast-forward"` or `"Clean rebase · 4 commits · 0 conflicts"`
    - Amber: `"3-way merge · 2 conflicts in src/auth.ts (click to inspect)"`
- **Standard-Git Mechanics:** Uses Git's in-memory `git merge-tree --write-tree --messages` (Git 2.38+) with debounced async worker cancellation so zero files in the working tree or `.git/index` are touched during hover/drag.

### Innovation 2: Smart Staging Lanes ("Commit Buckets") & Quarantine Lane
- **Problem Solved:** Developers frequently edit multiple unrelated things at once (a bugfix, half a feature, and temporary `console.log` / debug flags). Traditional GUIs force repetitive stage/unstage choreography per commit.
- **Visual & Interaction Design:**
  - In the Staging Workbench, instead of a single flat "Staged" list, users can open **2–5 parallel Staging Lanes ("Commit Buckets")**, each with its own draft commit message (`Bucket A: Fix token refresh`, `Bucket B: Refactor sidebar`).
  - Drag entire files, individual diff hunks, or selected lines into any lane. Each lane updates its live file/hunk summary and **Commit All Lanes Sequentially** button (`Commit A → Commit B`)—creating clean, atomic commits in one click.
  - **The Quarantine Lane ("Keep Local / Do Not Commit"):** A dedicated lane for temporary debug prints, local `.env` tweaks, or test harnesses. Items in Quarantine are excluded from "Stage All", visually shielded from accidental commits, and automatically preserved across branch switches via temporary patch stashing.
- **Standard-Git Mechanics:** 100% standard Git. Each non-active lane is maintained as an isolated temporary index file (`GIT_INDEX_FILE=.git/gcosmos/lanes/<id>.index`) or deterministic unified patch set. Your working directory and primary `.git/index` remain standard at all times.

### Innovation 3: Visual Time Machine & Fearless Undo (`⌘Z` / `Ctrl+Z`)
- **Problem Solved:** `git reflog` is cryptic, CLI-only, and cannot recover discarded *uncommitted* changes or partially staged hunks.
- **Visual & Interaction Design:**
  - Every mutating or destructive action in gCosmos (discard hunk, reset hard, rebase, amend, drop stash, delete branch, force-checkout) records a node on the **Visual Time Machine** drawer.
  - Scrub through a visual timeline showing exact *Before → After* states (`HEAD`, branch refs, index, and working-tree diff) and click **Restore State** or press `⌘Z` / `Ctrl+Z` to roll back safely.
- **Standard-Git Mechanics:** Prior to mutating operations, gCosmos creates an unreferenced tree/commit snapshot via `git stash create` (or `git write-tree` + `git commit-tree` when index vs worktree differ) and logs the OID + timestamp + action summary in `.git/gcosmos/time-machine.jsonl`. Because snapshots are standard Git objects, recovery is instant and garbage-collection-safe during the configurable retention window (e.g., 30 days via pinned ref namespace `refs/gcosmos/snapshots/*` or local reflog).

### Innovation 4: Semantic "Block Lego" 3-Way Conflict Resolver + Blame Context
- **Problem Solved:** Raw `<<<<<<< / ======= / >>>>>>>` conflict markers hide the common ancestor and force manual text surgery without explaining *why* both sides changed the same lines.
- **Visual & Interaction Design:**
  - **Conflict Manifest Rail:** Shows live progress (`2 of 5 files resolved`) and separates *Auto-Resolvable Trivial Conflicts* (whitespace, sorted imports, non-overlapping adjacent lines) with a `"Review Auto-Resolved"` badge.
  - **Block-Level Stacking Pills:** For every conflicting hunk, view **Ours**, **Base (Ancestor)**, and **Theirs** with word/character-level diff highlighting. Clickable pills in the Result pane let you compose resolutions like Lego blocks: `[Ours]`, `[Theirs]`, `[Ours → Theirs]`, `[Theirs → Ours]`, or inline edit with full syntax highlighting.
  - **"Why Did This Conflict?" Blame Pills:** Above each conflicting block, gCosmos displays the originating commit pill from each branch (`Alice · 2h ago · "fix: validate expiry"` vs `Bob · yesterday · "refactor: auth middleware"`), clicking opens the full originating commit diff.
- **Standard-Git Mechanics:** Reads stage `1` (base), `2` (ours), `3` (theirs) blobs directly from the Git index via `gitoxide`/`git2`, writes resolved output to the working file, and marks resolved only when the user confirms (validating zero leftover conflict markers before `git add`).

### Innovation 5: Visual Rebase Studio & Smart Hunk Absorb
- **Problem Solved:** `git rebase -i` is unforgiving, splitting an older commit mid-branch takes 5 manual CLI steps, and figuring out which ancestor commit a fix belongs to requires manual `git log -S` hunting.
- **Visual & Interaction Design:**
  - **Storyboard Interactive Rebase:** Drag commit cards to reorder, drop one onto another to **Squash** or **Fixup**, double-click to **Reword**, or toggle **Edit / Drop**, with a live preview of the rewritten topology and pre-flight conflict flags per commit.
  - **1-Click Split Historical Commit:** Right-click any unpushed commit → *"Split Commit"*. gCosmos opens it directly inside the familiar **Smart Staging Lanes** workbench so you visually separate its hunks into Commit 1 and Commit 2 without touching a terminal.
  - **Visual Smart Absorb:** When you have unstaged bugfixes for commits earlier in your branch, click **Analyze Absorb**. gCosmos traces line-level blame back to unpushed commits on your branch and draws glowing Violet/Amber target arrows from each dirty hunk directly to its originating ancestor commit (`fixup!`). One click applies all fixups cleanly.
- **Standard-Git Mechanics:** Uses `GIT_SEQUENCE_EDITOR` / `GIT_EDITOR` non-interactive script injection with `git rebase -i --autosquash`, backed by Time Machine pre-rebase snapshots.

### Innovation 6: Worktree Orbit & Local Stacked Branches
- **Problem Solved:** Switching branches kills running builds, invalidates IDE caches, or interrupts long test suites; meanwhile, stacked PR workflows normally require third-party SaaS CLIs like Graphite.
- **Visual & Interaction Design:**
  - **Worktree Orbit:** Dedicated sidebar ring showing the primary repo and every linked `git worktree` as satellite planets with branch badges, dirty-file rings, and optional `lCosmos` active-port / `tCosmos` terminal pills. Spawn a new worktree for a PR review or parallel build in 1 click (with optional `.env` / `node_modules` symlink/copy hooks) and prune cleanly when merged.
  - **Local Stacked Branches & 1-Click Restack Cascade:** gCosmos automatically visualizes parent → child branch chains (`feat/api` → `feat/ui` → `feat/tests`) directly on the Constellation. Amending or rebasing `feat/api` shows an amber **"2 Child Branches Need Restack"** pill; clicking **Restack Cascade** runs a dry-run across the whole chain and rebases dependent branches sequentially with `--update-refs` semantics.
- **Standard-Git Mechanics:** Native `git worktree add/list/remove/prune` and `git rebase --onto` / `--update-refs` (Git 2.38+), storing optional stack parent hints in `.git/config` (`branch.<name>.gcosmos-parent`)—100% local and tool-agnostic.

### Innovation 7: Visual Bisect Detective ("Bug Hunter Timeline")
- **Problem Solved:** `git bisect` is one of Git's highest-ROI debugging superpowers, yet almost nobody uses it because tracking steps in the CLI feels blind and tedious.
- **Visual & Interaction Design:**
  - Select a known *Good* commit and a *Bad* commit on the graph to launch **Bisect Detective** mode.
  - The graph visually dims eliminated commits and highlights the shrinking suspect range with a progress banner (`~4 steps remaining · 14 commits left`).
  - Test manually with giant **Good / Bad / Skip** action pills, OR attach a local shell command (`npm test`, `cargo test -p foo`) to run **Auto-Bisect** with live streaming test logs per step until the exact offending commit lights up in Coral-Red.
- **Standard-Git Mechanics:** Orchestrates native `git bisect start/good/bad/skip/run/reset` with Time Machine recovery if dirty files exist (auto-stash prompt).

### Innovation 8: Code Archaeology, File Time-Slider & Repo Bloat Radar
- **Problem Solved:** Investigating how a function evolved, finding when a line was deleted, auditing why `.git` grew to 2 GB, or debugging why `.gitignore` missed a file normally requires arcane Git flags.
- **Visual & Interaction Design:**
  - **File & Function Time-Slider:** Open any file (or highlight any function/block) to scrub a smooth horizontal timeline (`git log -L` / `--follow`) watching the code morph step-by-step across commits, paired with an optional **Blame Age Heatmap** gutter.
  - **Pickaxe & Regex Search (`-S` / `-G`):** Instant search bar for *"Who added or removed this symbol/string?"* across all history.
  - **Repo Bloat Radar:** Interactive treemap of `.git` object sizes showing the heaviest historical blobs (e.g., accidentally committed `.zip`, `.mp4`, or `node_modules`) and stale merged branches ready for batch cleanup.
  - **`.gitignore` Visual Debugger:** Hover or drop any ignored/tracked file to see the *exact file and line number* (`.gitignore:42`, `~/.gitignore_global:7`, `.git/info/exclude:3`) matching it via `git check-ignore -v`.

### Innovation 9: Live Command Transparency Tape & Git Doctor
- **Problem Solved:** Developers distrust GUIs that hide errors or silently break SSH signing, line endings, or Windows long paths.
- **Visual & Interaction Design:**
  - **Live Command Transparency Tape:** Toggleable slim ticker/drawer logging every `git` command invoked by gCosmos, execution duration (`14 ms`), working directory, exit code, stdout/stderr, and a **Copy CLI** button.
  - **Git Doctor (inspired by `tCosmos` System Doctor):** One-click diagnostic health panel checking:
    - `git` binary version & path (detecting old Git `< 2.38` missing `merge-tree` / `--update-refs`)
    - SSH agent & key reachability (`ssh -T`, macOS Keychain, 1Password SSH agent, Windows OpenSSH)
    - GPG / SSH commit signing (`gpg.format`, `user.signingkey`)
    - Credential helper status (Git Credential Manager / macOS `osxkeychain`)
    - Line-ending & filesystem traps (`core.autocrlf`, `core.longpaths`, `core.ignorecase` mismatches)
    - Stale `.git/index.lock` detection (cross-checking live PIDs via `lCosmos`-style process inspection before offering safe removal).

### Innovation 10: Cosmos Multi-Repo Exposé (`⌘⇧O` / `Ctrl+Shift+O`) & Menu Bar / Tray Companion
- **Problem Solved:** Modern developers work across 5–20 repositories (microservices, mono/polyrepos, docs, infra) and constantly forget which repos have unpushed commits, dirty worktrees, or stale branches.
- **Visual & Interaction Design:**
  - **Multi-Repo Exposé:** Full-window bird's-eye grid of all tracked repositories grouped by workspace/folder, showing current branch, dirty count, ahead/behind arrows, stash count, active worktree count, and last commit timestamp.
  - **Batch Actions:** *"Fetch All Clean"* or *"Pull Fast-Forward Safe Repos"* in parallel background workers with live progress rings.
  - **Menu Bar (macOS) & System Tray (Windows) Companion:** Lightweight status popover showing dirty/unpushed repos at a glance, quick *"Open in gCosmos"*, and background fetch notifications.

---

## 3. Complete "Everything Git" Feature Matrix (Scope & Release Strategy)

Every standard and advanced Git capability is mapped across **MVP (v0.1)**, **v1.0**, and **v1.5+**:

| Domain | Capabilities | v0.1 (MVP) | v1.0 | v1.5+ |
| :--- | :--- | :---: | :---: | :---: |
| **Repositories** | Open local repo, scan workspace folders, `git init`, `git clone` (HTTPS/SSH + progress + submodule recurse), recent/pinned groups | ✅ | ✅ | ✅ |
| **Working Tree & Staging** | File status tree & flat list, stage/unstage file/hunk/line, discard with Time Machine safety, untracked file preview | ✅ | ✅ | ✅ |
| **Creative Staging** | Smart Staging Lanes ("Commit Buckets"), Quarantine ("Keep Local") Lane, commit templates, conventional-commit helper | — | ✅ | ✅ |
| **Diff Viewer** | Unified & side-by-side diffs, syntax highlighting, character/word-level intra-line diffs, whitespace toggle, context expansion | ✅ | ✅ | ✅ |
| **Rich Media & Structural Diffs** | Visual Image Diff (Side-by-side, Onion-skin opacity, Wipe slider for PNG/JPG/SVG/WebP), JSON/structured diff mode | — | ✅ | ✅ |
| **Commit Graph** | Virtualized multi-lane DAG, branch/tag/HEAD/remote pills, search/filter by author/message/SHA/file, branch lane hiding | ✅ | ✅ | ✅ |
| **Living Constellation** | 3 Semantic Zoom Orbits (Macro Capsules / Standard / Micro Heat) + Live Drag-Drop Dry-Run Ghost Previews (`merge-tree`) | — | ✅ | ✅ |
| **Commits & Signing** | Commit, Amend, Commit Author/Date override, GPG & SSH commit signing + signature verification badges, Git hooks live output | ✅ (basic + amend) | ✅ | ✅ |
| **Branches & Tags** | Create/rename/delete/checkout branches, upstream tracking UI, lightweight & annotated tags, push/delete tags, detached HEAD banner | ✅ | ✅ | ✅ |
| **Remotes & Sync** | Multi-remote management, Fetch / Fetch All / Prune, Pull (merge / rebase / ff-only), Push / Push New Branch / `--force-with-lease` | ✅ | ✅ | ✅ |
| **Merge, Cherry-Pick, Revert** | Merge (ff / no-ff / squash), Cherry-pick single & range, Revert commit/merge-commit, Abort/Continue in-progress state banner | ✅ (merge/cherry-pick) | ✅ | ✅ |
| **Conflict Resolution** | Conflicted file manifest, 3-way editor (Ours/Base/Theirs/Result), block-stacking Lego pills, auto-resolve trivial, Blame Context Pills | — | ✅ | ✅ |
| **Interactive Rebase & Absorb** | Drag-drop Rebase Studio (pick/reword/edit/squash/fixup/drop), 1-click Split Historical Commit, Visual Smart Absorb arrows | — | ✅ | ✅ |
| **Stashes & Patches** | Create/apply/pop/drop/branch-from-stash, stash diff preview, Export/Import `.patch` (`format-patch` / `am` / `apply`) | ✅ (basic stash) | ✅ | ✅ |
| **Worktrees & Stacks** | Worktree Orbit (add/open/switch/prune), Local Stacked Branch detection, 1-click Restack Cascade (`--update-refs`) | — | ✅ | ✅ |
| **Time Machine & Reflog** | Reflog viewer, automatic pre-action Time Machine snapshots (including uncommitted edits), `⌘Z` / `Ctrl+Z` restore | — | ✅ | ✅ |
| **Submodules, Subtree & LFS** | Submodule status/init/update/sync/add, Git LFS tracking/lock/unlock/pull/prune, `git subtree` add/pull/push | — | ✅ (Submodules + LFS) | ✅ (+ Subtree) |
| **Bisect & Archaeology** | Visual Bisect Detective + auto-test runner, File/Function Time-Slider (`log -L`), Blame Heatmap, Pickaxe (`-S`/`-G`) search | — | — | ✅ |
| **Repo Health & Config** | Live Command Tape, Git Doctor, `.gitignore` Debugger (`check-ignore -v`), visual `.gitconfig` / `.gitattributes` editor, Bloat Radar, `git gc` / `archive` / `bundle` | ✅ (Command Tape + Doctor v1) | ✅ | ✅ (+ Bloat Radar) |
| **Multi-Repo & Suite** | Cosmos Multi-Repo Exposé (`⌘⇧O` / `Ctrl+Shift+O`), Batch Fetch, Menu Bar / System Tray companion, `tCosmos` / `lCosmos` links | — | ✅ (Exposé) | ✅ (+ Tray/Companion) |
| **Optional Forge Bridge** | Read-only local integration (GitHub / GitLab / Bitbucket / Gitea): auto-reuses `gh` / `glab` CLI auth when present or local PAT via OS Keychain/Credential Manager for PR status badges, CI checks, and 1-click Checkout PR branch/worktree | — | — | ✅ (100% opt-in) |

---

## 4. Visual Design System & Desktop UX Architecture

### 4.1 Spatial Window Layout

```text
+---------------------------------------------------------------------------------------------------+
| [g] Repo Switcher v   | main  ^2 v0  | [Fetch] [Pull] [Push] | [Worktree] [Undo] | [Cmd+K] [Doc]  |
+----+------------------+--------------------------------------+------------------------------------+
| R  | WORKSPACE        | CENTRAL OBSERVATORY CANVAS           | INSPECTOR / DIFF WORKBENCH         |
| E  | - Working Tree 4 | (Mode Tabs: Graph | Staging |        | (Zen Zoom: Cmd+Shift+Return /      |
| P  | - Lanes (2)      |  Conflicts | Rebase | Bisect)        |  Ctrl+Shift+Z)                     |
| O  | - Stashes (3)    |                                      |                                    |
|    |                  |  *   feat/ui (HEAD)  [+42 -8]        |  src/auth/session.ts     [3-Way]   |
| R  | LOCAL BRANCHES   |  |\  "Add token refresh pill"        |  @@ -41,6 +41,12 @@ [Stage Hunk]   |
| A  | * main           |  | * feat/api                        |   41   const exp = token.exp;      |
| I  |   feat/api   ^1  |  |/  "Expose refresh endpoint"       |  -42 - if (exp < now) return null; |
| L  |   feat/ui    ^2  |  *   main  origin/main               |  +42 + if (isExpired(exp)) {       |
|    |                  |  |   "Merge PR #104"                 |  +43 +   return refresh(token);    |
| [+] | WORKTREES (2)   |                                      |  +44 + }                           |
|    |                  |  [Ghost Preview Pill on Drag-Hover]  |                                    |
|    | REMOTES / TAGS   |                                      |  [Lane A] [Lane B] [Quarantine]    |
+----+------------------+--------------------------------------+------------------------------------+
| >_ git status --porcelain=v2 (11ms) | git merge-tree --write-tree (24ms)         [Command Tape ^] |
+---------------------------------------------------------------------------------------------------+
```

### 4.2 Visual Craft & Ergonomics Standards

- **Platform-Native Chrome:**
  - **macOS:** Translucent `NSVisualEffectView` sidebar vibrancy, native unified toolbar, SF Symbols iconography, smooth trackpad pinch/pan on the Constellation graph, native menu bar quick-status popover.
  - **Windows:** Windows 11 DWM Mica / Acrylic / Tabbed backdrop options (matching `tCosmos`), custom frameless titlebar with native snap-layout support, crisp Segoe/Inter + JetBrains Mono typography, Windows system tray companion.
- **Zen Diff / Graph Zoom (`⌘⇧↩` / `Ctrl+Shift+Z`):** Instantly expands the active Diff Workbench or Conflict Resolver to 100% viewport width without closing sidebars permanently (matching `tCosmos` Phase 1 Pane Zen Zoom).
- **Colorblind-Safe Palette & Observatory Themes:** Dark Observatory (default) and Daylight Observatory themes using perceptually distinct, colorblind-tested rail hues (Solar Coral, Cosmic Violet, Sky Cyan, Emerald Teal, Amber Gold, Rose).
- **Diff Clarity:** Syntax-highlighted code via Tree-sitter, intra-line word/character diff highlighting, invisible whitespace glyphs toggle, line-number click/drag selection for 1-click partial line staging, and an interactive **Image Diff Wipe / Onion-Skin Slider**.
- **Keyboard-First Power:** Global `⌘K` / `Ctrl+K` Command Palette covering 100% of Git and UI actions, Vim-style navigation (`j`/`k` across commits/files/hunks), and single-key stage/unstage/commit shortcuts when focused on the workbench.

---

## 5. Logical System Architecture & Platform Strategy

### 5.1 System Architecture Diagram

```mermaid
flowchart TD
    UI["Desktop UI (SwiftUI/AppKit on macOS · React+TS+Canvas on Windows)"] --> BRIDGE["Typed IPC / ViewModel Bridge"]
    BRIDGE --> FACADE["gCosmos Engine Facade"]

    FACADE --> READ["Fast Git Read Engine (gitoxide/gix + git2)"]
    FACADE --> CLI["Git CLI Mutation Runner (Arg-Array Process + Stream)"]
    FACADE --> GRAPH["Constellation Graph & Dry-Run Planner (merge-tree)"]
    FACADE --> DIFF["Diff, Tree-sitter & Blame Engine"]
    FACADE --> SNAP["Visual Time Machine & Staging Lanes Manager"]
    FACADE --> WATCH["Debounced FS Watcher (FSEvents / ReadDirectoryChangesW)"]
    FACADE --> DIAG["Git Doctor & Command Transparency Tape"]
    FACADE --> STORE["Versioned Local Persistence (JSON / SQLite cache)"]

    READ --> GITDB[("Standard .git Repository & Worktrees")]
    CLI --> GITBIN["Real System git Binary + Credential Helper + SSH/GPG"]
    GITBIN --> GITDB
    WATCH --> GITDB
    SNAP --> GITDB
```

### 5.2 Core Architectural Decisions (Summarized from ADRs)

1. **Desktop Stack ([ADR-001](adr/ADR-001-stack-and-architecture.md)) — Confirmed Option A (Windows-First):**
   - **Cosmos Suite Dual-Native + Shared Rust Core:** **Windows** (`Tauri 2` WebView2 + `React 18` + `TypeScript` + `Zustand` + modular Rust `crates/`) ships first while keeping every core crate (`gcosmos-core`, `gcosmos-git-read`, `gcosmos-graph`, `gcosmos-snapshot`, etc.) strictly platform-neutral. **macOS** (`Swift 5.9+` / `SwiftUI` / `AppKit` / `CoreGraphics`) follows cleanly by binding into the exact same Rust core via UniFFI.
2. **Hybrid Git Engine ([ADR-002](adr/ADR-002-hybrid-git-engine-and-safety.md)):**
   - **Embedded Rust (`gitoxide`/`gix` + `git2`) for Reads:** Sub-millisecond status checks, commit graph traversal, tree/blob diffing, blame, and object inspection—zero process-spawn overhead.
   - **Real `git` CLI Subprocesses for Mutations & Network:** Every commit, fetch, pull, push, merge, rebase, worktree, submodule, LFS, and signing operation runs through the user's real `git` binary with explicit `Command` argument arrays (zero shell string interpolation), preserving 100% compatibility with hooks, `.gitconfig` includes, SSH agents, GPG/SSH signing, and credential helpers.

---

## 6. Proposed Repository Structure

Aligned directly with `LocalCosmos` and `tCosmos`:

```text
gCosmos/
  README.md
  CHANGELOG.md
  AGENTS.md
  assets/
    brand/                      # Observatory "g" icon sources (Coral-Amber + Cosmic Violet)
    themes/                     # Shared dark/light palette tokens & Tree-sitter theme maps
  docs/
    competitive-landscape-and-ux-research.md
    gcosmos-product-and-architecture-plan.md
    adr/
      ADR-001-stack-and-architecture.md
      ADR-002-hybrid-git-engine-and-safety.md
  macos/                        # Native macOS edition (or UniFFI-backed SwiftUI host)
    Package.swift
    Assets/
    scripts/                    # build_app.sh, generate_icon.swift, install.sh
    Sources/gCosmos/
    Tests/
  windows/                      # Windows Tauri 2 + React + Rust workspace (or cross-platform Tauri)
    Cargo.toml
    apps/
      desktop/
        package.json
        src/
          features/
            constellation/      # Living Commit Graph + Semantic Zoom + Ghost Preview
            staging/            # Smart Staging Lanes + Quarantine + Diff Workbench
            conflicts/          # Semantic Block-Lego 3-Way Resolver + Blame Pills
            rebase/             # Visual Rebase Studio + Smart Absorb
            worktrees/          # Worktree Orbit + Stacked Branches
            bisect/             # Visual Bisect Detective
            archaeology/        # File Time-Slider + Bloat Radar + .gitignore Debugger
            expose/             # Multi-Repo Exposé
            diagnostics/        # Live Command Tape + Git Doctor
          bridge/               # Typed Tauri IPC contracts
          stores/               # Zustand state (never huge raw diff blobs)
        src-tauri/
    crates/
      gcosmos-core/             # Platform-neutral domain types, lane math, contracts
      gcosmos-git-read/         # gitoxide (gix) + git2 fast read engine
      gcosmos-git-cli/          # Safe arg-array git runner, streaming output, askpass bridge
      gcosmos-graph/            # Topological layout, semantic zoom capsule compression, dry-run merge-tree
      gcosmos-diff/             # Myers/Histogram diff, intra-line word diff, image diff metadata
      gcosmos-snapshot/         # Visual Time Machine & Smart Staging Lanes (GIT_INDEX_FILE)
      gcosmos-watcher/          # Debounced FSEvents / ReadDirectoryChangesW + lock-file awareness
      gcosmos-diagnostics/      # Git Doctor checks, command tape redaction, environment probe
      gcosmos-persistence/      # Versioned JSON settings, repo groups, SQLite history cache
      gcosmos-probe/            # Headless diagnostic & benchmark CLI (mirrors tCosmos terminal-probe)
```

---

## 7. Core Domain Contracts, IPC & Performance Architecture

### 7.1 Core Domain Models (Platform-Neutral)

- `RepoSummary`: `{ id, rootPath, commonGitDir, activeWorktreePath, headRef, detachedSha, ahead, behind, dirtyCount, conflictedCount, activeOperation (None | Merge | Rebase | CherryPick | Bisect), currentActionCount }`
- `GraphNode` & `GraphLane`: `{ oid, shortOid, parents[], author, timestamp, summary, signatureStatus, refs[], laneIndex, parentEdges[], zoomCapsuleId }`
- `DryRunPreview`: `{ operationKind, sourceRef, targetRef, outcome (FastForward | CleanMerge | CleanRebase | Conflicts), conflictedPaths[], resultingCommitCount, estimatedDiffSummary }`
- `StagingLane`: `{ id, name, kind (Standard | Quarantine), draftMessage, indexFilePath, stagedFiles[], patchCount }`
- `ConflictFile`: `{ path, status, blocks[{ id, baseLines, oursLines, theirsLines, blameOurs, blameTheirs, autoResolved, resolution }] }`
- `SnapshotEntry`: `{ id, timestamp, actionLabel, headBefore, branchBefore, indexTreeOid, worktreeSnapshotOid, restorable }`
- `GitCommandEvent`: `{ id, repoId, commandDisplay, argvRedacted[], cwd, startedAt, durationMs, exitCode, stdoutPreview, stderrPreview }`

### 7.2 Scaling to 100k+ Commits & Giant Diffs

- **Chunked Streaming Graph Walker:** Load the first 500 visible commits in `< 30 ms` via `gix` rev-walk; stream remaining commits in background pages of 2,000 while computing lane coordinates incrementally off the UI thread.
- **Virtualized Canvas Rendering:** Never mount thousands of DOM/SwiftUI rows for graph edges. Render rails and Bézier curves on a virtualized 2D Canvas/WebGL layer (Windows) or `CoreGraphics`/`CALayer` canvas (macOS) displaying only viewport rows + 1-screen overscan.
- **Bounded Diff Streaming:** Files over 10,000 changed lines or 2 MB render progressively with virtualized hunk windows and an explicit *"Load Full Diff"* toggle for minified assets.
- **Coalesced File Watching:** Ignore `.git/objects/`, `.git/logs/` bursts and `node_modules`/`target` churn; debounce filesystem events (150 ms) and gate concurrent `status` scans with single-flight cancellation.

### 7.3 Quantitative Performance Gates

| Metric | Target Gate (MVP / v1.0) |
| :--- | :--- |
| **Cold App Launch (to interactive UI)** | `< 450 ms` on Apple Silicon macOS; `< 800 ms` on Windows 11 |
| **Open & Render 10k-Commit Repo (First Paint)** | `< 150 ms` |
| **Open & Render 100k-Commit Repo (First Interactive Page)** | `< 350 ms` (background walk non-blocking) |
| **Working-Tree Status Refresh (50k-file repo)** | `< 120 ms` via `gix` / FS monitor |
| **Live Drag-Hover Dry-Run Preview (`merge-tree`)** | `< 80 ms` (typical) / cancelled immediately on cursor exit |
| **Idle Memory Footprint (1 medium repo open)** | `< 90 MB` (macOS native) · `< 160 MB` (Windows Tauri WebView2) |
| **Graph Scroll Frame Rate** | Steady `60 fps` (or `120 fps` ProMotion) with zero main-thread blocking |

---

## 8. Cross-Platform Edge Cases (macOS & Windows Compatibility)

### 8.1 Windows Compatibility Matrix
- **NTFS Case-Insensitivity & Path Length:** Detect `core.ignorecase` mismatches and paths approaching 260 characters (`core.longpaths = true` check in Git Doctor; `\\?\` extended-path awareness).
- **Line Endings (`CRLF` vs `LF`):** Detect `.gitattributes` vs `core.autocrlf` conflicts before showing false-positive "entire file modified" diffs.
- **Toolchains & WSL:** Support Git for Windows (`git.exe`), Windows OpenSSH vs Git-bundled SSH, Git Credential Manager (GCM), and repositories inside WSL2 (`\\wsl.localhost\...` — detect and warn about 9P filesystem latency or offer native WSL `git` execution bridge).
- **Antivirus & `.git/index.lock` Contention:** Exponential backoff retry (up to 600 ms) on transient `index.lock` contention during Windows Defender scans; never blindly delete lock files without PID verification.

### 8.2 macOS Compatibility Matrix
- **APFS Case-Insensitivity:** Warn when two commits introduce files differing only in case (`Button.tsx` vs `button.tsx`).
- **Git Binary Resolution:** Prefer Homebrew / user-configured `git` (`/opt/homebrew/bin/git`, `/usr/local/bin/git`) or Xcode CLT `/usr/bin/git`, verifying version `>= 2.38` for `merge-tree` and `--update-refs` (with graceful fallback when older).
- **Signing & Keychain:** Seamless support for macOS Keychain, SSH Agent (`SSH_AUTH_SOCK`), Touch ID-gated keys, and 1Password SSH signing (`op-ssh-sign`) without hanging background non-interactive fetches.
- **Noise Hygiene:** Offer smart default ignore hints for `.DS_Store` and AppleDouble `._*` files.

---

## 9. Security, Privacy & Safety Model

1. **Zero Command Injection:** Every `git` invocation passes structured argument vectors (`argv[]`) directly to `exec`/`CreateProcess` — **never** `sh -c` or `cmd /C`. Branch names or filenames containing `;`, `$()`, quotes, or `--upload-pack=` cannot execute arbitrary commands (`--` pathspec separators enforced everywhere).
2. **Untrusted Repository Protection:** Before auto-running background status, hooks, or custom diff filters in a newly opened directory, inspect `safe.directory` ownership and check repo-local `.git/config` for suspicious overrides (`core.fsmonitor`, `core.sshCommand`, `diff.*.textconv`)—prompting the user in a clear trust banner (inspired by VS Code Workspace Trust).
3. **Zero Plaintext Credential Storage:** Never store Git passwords, SSH passphrases, or Forge tokens in plaintext on disk. Delegate Git auth to native OS credential helpers (`osxkeychain`, `manager` / Windows Credential Manager) and SSH agents, with a secure `GIT_ASKPASS` / `SSH_ASKPASS` ephemeral IPC prompt if interactive input is required. For the optional Forge Bridge (v1.5+), automatically detect and reuse existing `gh` (GitHub CLI) or `glab` (GitLab CLI) sessions when available, falling back to an easy local PAT stored strictly in Windows Credential Manager / macOS Keychain—zero external OAuth servers.
4. **Redacted Logs:** Command Transparency Tape and diagnostic exports automatically redact bearer tokens, URL embedded credentials (`https://user:TOKEN@...`), and `Authorization` headers.

---

## 10. Phased Implementation Roadmap (Phase 0 – Phase 6)

| Phase | Milestone | Key Deliverables & Verification Gate |
| :--- | :--- | :--- |
| **Phase 0** | **Foundation, Benchmarks & `gcosmos-probe` (Windows-First)** | Repo scaffolding (`windows/` + platform-neutral Rust `crates/`), Cosmos `g` icon assets, `gcosmos-probe` CLI benchmarking `gix` vs `git2` vs `git` CLI on a 50k+ commit repo; validate latency targets and finalize UniFFI export surface. |
| **Phase 1** | **Observatory Core, Graph v1 & Diff Workbench** | Open/clone/init repos, fast working-tree status, virtualized commit graph v1, syntax-highlighted unified & side-by-side diffs, hunk & line staging/unstaging, basic commit & amend. |
| **Phase 2** | **Daily Git Mastery, Command Tape & Git Doctor** | Branches, tags, remotes, fetch/pull/push/`--force-with-lease`, merge, cherry-pick, revert, stash manager, Live Command Transparency Tape, Git Doctor health checks, `⌘K` Command Palette. |
| **Phase 3** | **Creative Core: Ghost Previews, Lanes & Time Machine** | Living Constellation 3 Semantic Zoom Orbits, live drag-drop `merge-tree` Ghost Previews, Smart Staging Lanes ("Commit Buckets") + Quarantine Lane, Visual Time Machine (`⌘Z` / `Ctrl+Z` snapshot recovery). |
| **Phase 4** | **Block-Lego Conflict Resolver & Rebase Studio** | 3-way semantic conflict resolver with Blame Context Pills & trivial-conflict auto-solve, Drag-Drop Rebase Studio, 1-click Split Historical Commit, Visual Smart Hunk Absorb arrows. |
| **Phase 5** | **Worktree Orbit, Stacked Branches, Submodules & LFS** | 1-click Worktree Orbit (`lCosmos`/`tCosmos` links), automatic local Stacked Branch detection + Restack Cascade, Submodule manager, Git LFS lock/pull/track UI, Image Wipe/Onion Diff. |
| **Phase 6** | **Archaeology, Bisect, Exposé, Forge Bridge & macOS Edition** | Visual Bisect Detective + auto-test runner, File/Function Time-Slider & Blame Heatmap, Pickaxe search, `.gitignore` Debugger, Repo Bloat Radar, Cosmos Multi-Repo Exposé (`⌘⇧O`), Menu Bar/Tray Companion, optional `gh`/`glab`/PAT Forge PR/CI badges, and `macos/` SwiftUI + UniFFI parity rollout (or earlier parallel macOS milestones once shared Rust `crates/` stabilize). |

---

## 11. Risks, Mitigations & Confirmed Decisions

### Key Engineering Risks
- **`gitoxide` (`gix`) API Coverage:** While `gix` excels at status, pack reading, and rev-walks, certain edge cases (complex blame options or shallow/partial clones) may still require fallback to `git2` or `git` CLI. *Mitigation:* Hide all read operations behind `gcosmos-git-read` traits so individual queries can migrate seamlessly to `gix` as it matures.
- **Older System `git` Versions (`< 2.38`):** `git merge-tree --write-tree` and `git rebase --update-refs` require Git 2.38+. *Mitigation:* Detect `git --version` at startup via Git Doctor; disable Ghost Preview gracefully or prompt one-click Git upgrade while keeping all core workflows functional.
- **Canvas Parity Across Dual Native Editions:** Replicating complex interactive animations (Ghost Graph, Smart Absorb arrows, Image Wipe) in both SwiftUI/AppKit and React/WebView2 doubles frontend effort. *Mitigation:* Keep all layout math, diff computation, dry-run simulation, and state transitions in the shared Rust `crates/` so each native frontend stays a thin, pure rendering layer.

### Confirmed Decisions (Ready for Phase 0)
1. **Architecture Track ([ADR-001](adr/ADR-001-stack-and-architecture.md)):** **Option A (Cosmos Suite Dual-Native + Shared Rust Core)** — `windows/` Tauri 2 + React + modular Rust `crates/`, paired with `macos/` Swift/SwiftUI/AppKit binding to the shared Rust core via UniFFI.
2. **Build Sequencing:** **Windows-first** rollout, keeping all Rust `crates/` strictly OS-agnostic so `macos/` attaches cleanly without rewriting Git, graph, snapshot, or diff logic.
3. **Optional Forge Bridge (v1.5+):** **Auto-detect and reuse `gh` / `glab` CLI auth when installed**, with effortless local-PAT fallback stored in Windows Credential Manager / macOS Keychain (100% opt-in, zero external OAuth servers).
