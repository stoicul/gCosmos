# Changelog

All notable changes to **gCosmos** are documented in this file.

## [0.4.2] - 2027-01-01

### Windows: Safety, Conflict Resolver & UI Review
- Discarding a file saves a Time Machine snapshot first, and an interactive rebase now either finishes completely or leaves the branch as it was.
- Conflict Resolver: images, binary files and deleted-versus-changed files can be resolved by keeping one side, and a file can only be saved once every conflict is decided.
- Deleting branches, tags, stashes and worktrees, discarding, merging, rebasing and restacking ask for confirmation first.
- Failed Git commands keep their message on screen until dismissed. Results that arrive late no longer replace the project, file or pull request picked since.
- Orbit no longer refreshes in an endless loop. Only parents that were set by hand count as a stack.
- The first push of a new branch publishes it, and the updater checks the source and size of its download.
- Improved keyboard use, light themes and windows down to 960 px wide.

## [macos-v0.4.3] - 2026-12-24

### Energy & Background CPU/GPU Optimizations
- Added `WorkspaceFSEventsWatcher` (`CoreServices` `FSEvents`) to replace blind 3.5s/10s/30s repository polling storms with event-driven probing of only modified repositories, while filtering out noisy build/dependency/git-object directories (`node_modules`, `.build`, `target`, `DerivedData`, `.git/objects`, etc.).
- Added window occlusion, hide/minimize, and Low Power Mode awareness in `ObservatoryStore`, suspending polling timers while hidden/minimized/occluded, coalescing wakeups with timer `tolerance`, and flushing queued `FSEvents` changes upon becoming visible.
- Paused `AmbientEffectOverlay` snowfall animations when occluded/hidden and stepped down frame rate (`24fps` normal, `12fps` in Low Power Mode); switched `VisualEffectBackground` vibrancy to `.followsWindowActiveState` when unfocused.
- Added pure-Swift `.git/HEAD` & loose-ref fast-paths in `GitProcessRunner.readRepoSummary(lightweight: true)` to eliminate redundant `git` subprocess spawns during Space scans.
- Eliminated duplicate `buildTopology()` evaluation per render in `ConstellationWorkspaceView`.

## [0.4.1] - 2026-12-19

### Windows Release (`v0.4.1`) — Live Monitor, Constellation Canvas & Full-File Diff
- Built and released the Windows desktop binary (`gcosmos-desktop.exe`), `gcosmos-probe.exe`, and NSIS installer (`gCosmos_0.4.1_x64-setup.exe`), bringing Windows up to parity with `0.4.0` and `macos-v0.4.1`:
  - **Live** workspace, separated **History** (`Git History`), and interactive 2D **Constellation Canvas** with layer toggles, Origin remote hubs, PR wiring, and `Isolate` mode.
  - Updated branding text to **Git Cosmos** in window title, tray tooltip, and top navigation.
  - Added the Full-File Commit Diff modal (double-click or context menu in History/Live Changed Files) with unified/split switching, code-block folding, Hide Unchanged toggle, overview ruler, and in-file search (`Ctrl+F`).
  - Fixed stale changed files appearing when switching commits, merge commits, or worktrees (`inspectCommit` OID/generation guards and merge-commit diff handling).

### Projects Sidebar, Rail & UI Polish (Windows & macOS)
- Collapsed repositories inactive for more than 20 days into an expandable **Inactive (20d+)** group in `ProjectsSidebar` / `ProjectsSidebarView`.
- Improved collapsed sidebar rail scrolling and sizing on Windows (`app.css`), and added descriptive hover tooltips across workspace tabs, modals, stashes/tags, PR controls, and Orbit Studio actions.
- Fixed Windows Rust crate compilation imports and dependencies (`gcosmos-core`, `gcosmos-git-cli`, `gcosmos-git-read`).

## [macos-v0.4.2] - 2026-12-22

### App Lifecycle & Live Space Activity
- Removed the macOS top menu bar (`MenuBarExtra`) icon and service; gCosmos now runs strictly as a standard windowed macOS application.
- Auto-expanded collapsed Space folders in the Projects sidebar when live repository activity is detected.
- Filtered deleted/prunable worktrees and fixed live dirty-file activity detection across >30 modified/untracked files and paths containing spaces, plus guarded against deleted directories and untracked directories in working-tree diffs.

### Performance & UI Responsiveness
- Optimized `GitProcessRunner` with cached base environment, direct `git` binary resolution, and commit epoch caching.
- Decoupled live relative-age clock ticks (`LiveClockTicker`), added generation guards for branch/working-diff probes, and cached file mtimes in `ObservatoryStore`.
- Optimized `AmbientEffectOverlay` snowfall rendering (`rendersAsynchronously` + precomputed flakes), `ThemeEngine` hex color parsing & precomputed SwiftUI colors, `WindowAppearanceConfigurator` update caching, and `DiffEngine`/`SyntaxHighlighter` long-line and large-hunk guards.

## [macos-v0.4.1] - 2026-12-19

### Full-File Commit Diff Modal & Code Navigation
- Added the Full-File Diff modal (double-click or right-click **Open Full File Diff** on any file in History/Live) with full-file `--unified=999999` context, merge-commit/snapshot fallbacks, Unified/Split mode switching, collapsible unchanged code blocks, **Hide Unchanged**, and an interactive diff overview ruler.
- Added in-file diff search (`⌘F`, match counter, Next/Prev navigation, amber highlights, and automatic block unfolding).

### Commit Inspector & Branding
- Fixed stale changed files occasionally appearing from previous commits or worktrees when inspecting commits or switching worktree roots.
- Updated branding text to **Git Cosmos**.

## [0.4.0] - 2026-12-17

### Live Monitor, Git History & Dynamic Constellation Canvas
- Added the **Live** workspace with real-time checkout/worktree/branch activity radar, live file streaming diffs, Overall vs. Per-Commit branch diff views, and a dedicated **Live Follow** toggle scoped strictly to the Live section.
- Separated the standard Git commit-rail & inspector view into **History** (`Git History`), preserving Zoom Orbits (`Macro` / `Standard` / `Micro`), Ref Scopes (`Current` / `Local` / `All`), Ghost Merge Dry-Run drag-and-drop, and Commit Inspector.
- Built the new interactive 2D **Constellation Canvas** with pan/zoom, layer toggles (`Trees`, `Branches`, `PRs`, `Commits`, `Origin`), parallel main & linked worktree tracks, branch/stacked-branch connections, commit stars, stashes/tags, Origin remote hubs, wired Origin PRs (`headRef` → PR → `baseRef`), explicit `Isolate` subgraph dimming, and an on-demand Constellation Inspector.

### Full Native macOS Workbench & Resilient Settings Persistence
- Completed the native macOS SwiftUI/AppKit workbench (`Live`, `History`, `Constellation`, `Staging`, `Conflicts`, `Rebase`, `Orbit`, `Explore`, `ProjectsSidebar`, `ProjectTabBar`, `PrTabView`, `SettingsModal`, `UpdateService`, and `gCosmosCore` engine).
- Hardened `AppSettings` deserialization per-field across Swift and Rust (`from_json_lenient`) and persisted `liveFollowEnabled`, `graphScope`, `zoomOrbit`, `inspectorVisible`, and `lastProjectRoot` across restarts.

## [0.3.0] - 2026-12-17

### Settings, Themes, Transparency & Ambient Modes
- Added a full Settings modal (`Ctrl+,`, topbar gear icon) with Global/Repository `.gitconfig` editor (`user.name`, `user.email`, `init.defaultBranch`, `pull.rebase`, `fetch.prune`, `core.autocrlf`, `commit.gpgsign`, `push.autoSetupRemote`), workspace scan root, background auto-fetch, and preferred terminal selection.
- Added global color themes (`Cosmos`, `Developer`, and `macOS Classic` presets), custom accent color swatches, surface opacity slider, Windows 11 DWM Acrylic/Mica/Tabbed glass backdrop, and an extensible Ambient & Seasonal Modes system starting with Winter (Snowfall + interactive bottom snowdrift).
- Added per-project appearance overrides (color theme, accent color, opacity, and ambient mode) via the project right-click/palette popover and Settings (`Project Themes` tab), inherited automatically by linked worktrees.

### Projects Sidebar, Open PR Tabs & Multi-Worktree Tabs
- Added a persistent collapsible Left Projects Sidebar (`Ctrl+B`) listing workspace repositories with branch, dirty-file, PR, and worktree badges plus quick-jump sub-items.
- Added a per-project Tab Bar featuring the Main repository tab, linked Worktree tabs (with inline `+ Worktree`, terminal launch, and remove actions), and Open PR tabs (`gh` / `glab` integration).
- Added `PrTabView` displaying PR metadata, CI checks, changed files with syntax-highlighted unified/split diffs, one-click Checkout Branch, Open in Worktree Tab, in-memory Dry-Run Merge, and Open in Browser.

### Brand & Taskbar Icon
- Enlarged the Windows taskbar icon artwork to full-bleed (~99% canvas fill) with all 9 native Windows DPI ICO frames (`16..256px`).

## [0.2.0] - 2026-12-16

### Brand & Suite Alignment
- Aligned the Observatory `g` icon across SVG, React `BrandLogo`, Windows `.ico`/`.png`, and macOS `.iconset` scripts with `LocalCosmos` and `tCosmos` (horizontal `0°` Solar Amber orbital ring strictly behind the planet core and `#EA580C` Solar Coral-Orange core ring).

### Phase 1 & 2 — Visual Diff, Partial Staging & Daily Git Mastery
- Added `gcosmos-diff` crate with unified diff parsing, intra-line word-emphasis spans, untracked text/binary synthesis, single-hunk patches, and line-level partial patch synthesis.
- Implemented Unified & Split side-by-side `DiffViewer` with syntax highlighting, Zen Diff Zoom (`Ctrl+Shift+Z`), hunk & individual-line staging, and `StagingWorkbench` commit/amend composer.
- Added branch checkout/create/merge/delete, cherry-pick, revert, tag create/delete, fetch/pull/push, stash manager, `Ctrl+K` `CommandPalette`, and `CloneInitModal`.

### Phase 3 — Creative Core (Zoom Orbits, Ghost Previews, Smart Lanes & Time Machine)
- Added `compute_macro_capsules` to `gcosmos-graph` and 3 Semantic Zoom Orbits (`Macro` / `Standard` / `Micro`) plus live drag-drop `git merge-tree --write-tree` Ghost Previews.
- Created `gcosmos-snapshot` crate implementing Visual Time Machine (`Ctrl+Shift+T`, automatic pre-action snapshots in Git's object DB) and Smart Staging Lanes ("Commit Buckets" + Quarantine Shield + `Stage All Safe`).

### Phase 4 — Block-Lego 3-Way Conflict Resolver & Visual Rebase Studio
- Added 2-marker & diff3 conflict parser (`gcosmos-diff/src/conflicts.rs`) with trivial whitespace conflict detection and blame context (`gcosmos-git-cli/src/phase4.rs`).
- Built `ConflictResolver` with 3-way Lego stacking pills, Continue/Abort active operations, `RebaseStudio` storyboard (`Pick`/`Reword`/`Squash`/`Fixup`/`Drop`), and blame-traced **Visual Smart Hunk Absorb**.

### Phase 5 & 6 — Worktree Orbit, Stacked Branches, Archaeology, Bisect, Exposé, Tray & macOS Edition
- Built `OrbitStudio` (`git worktree` spawn/focus/prune + `tCosmos`/Explorer launch, local Stacked Branch detection + `Restack Cascade`, Submodules, Git LFS) and `ImageDiffViewer` (Side-by-Side, Wipe Slider, Onion-Skin).
- Built `ArchaeologyStudio` (`Bisect Detective`, `File Time-Slider & Blame Heatmap`, `Pickaxe` search, `.gitignore` Debugger, `Repo Bloat Radar`), `MultiRepoExposeModal` (`Ctrl+Shift+O` + batch fetch), opt-in `gh` PR panel, and Windows System Tray icon.
- Created native macOS SwiftUI edition scaffold under `macos/` (`Package.swift`, `AppIcon` `0°` equatorial generator, Menu Bar companion, `ObservatoryView`).

## [0.1.0] - 2026-12-16

### Phase 0 — Windows-First Foundation, Shared Rust Core & `gcosmos-probe`
- Added product vision, competitive UX research (14 Git/VCS tools), and ADRs ([ADR-001](docs/adr/ADR-001-stack-and-architecture.md), [ADR-002](docs/adr/ADR-002-hybrid-git-engine-and-safety.md)).
- Created Observatory `g` brand assets with a horizontal `0°` equatorial orbital disc and Windows icon generator (`windows/scripts/generate_icons.ps1`).
- Built modular platform-neutral Rust workspace (`gcosmos-core`, `gcosmos-git-read`, `gcosmos-git-cli`, `gcosmos-graph`, `gcosmos-diagnostics`, `gcosmos-probe`) and Windows Tauri 2 desktop shell.
