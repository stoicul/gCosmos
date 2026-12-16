# 🪐 gCosmos

**gCosmos** is a fast, local-first, intensely visual desktop Git observatory and workbench engineered to make *every* Git workflow obvious, creatively faster than the CLI, and fearlessly reversible — built on **100% standard `.git` repositories**.

Part of the **Cosmos Suite** alongside [`LocalCosmos`](../LocalCosmos) (ports & processes) and [`tCosmos`](../tCosmos) (native terminal manager).

## 💻 Platforms (Option A: Dual-Native + Shared Rust Core)

- **[Windows](./windows)** *(Verified & Active)*: Tauri 2 (WebView2 + System Tray) + React 18 + TypeScript + Zustand backed by a modular, platform-neutral Rust core (`gix` pure-Rust reads + safe arg-array `git` CLI mutations).
- **[macOS](./macos)** *(SwiftUI Companion + UniFFI-Ready)*: Native Swift 5.9+ / SwiftUI / AppKit (`NSVisualEffectView`, Menu Bar Extra, `macOS 13+`) with zero external SPM dependencies.

---

## ✨ Implemented Capabilities (Phases 0–6)

- **Living Commit Constellation:** Multi-lane Bézier DAG with **3 Semantic Zoom Orbits** (`Macro` Feature Capsules, `Standard` rails, `Micro` cards), commit search/filter, and **Live Drag-Drop `git merge-tree --write-tree` Ghost Previews**.
- **Visual Diff & Partial Staging Workbench:** Unified & Split side-by-side diffs, syntax highlighting, intra-line word diffs, **Image Diff** (Side-by-Side, Wipe Slider, Onion-Skin), Zen Diff Zoom (`Ctrl+Shift+Z`), hunk & individual-line staging, and Commit/Amend composer.
- **Smart Staging Lanes & Quarantine:** Drag files into parallel **Commit Buckets** (atomic `GIT_INDEX_FILE` commits on 100% standard Git) or the **Keep Local (Quarantine)** shield lane (`Stage All Safe`).
- **Visual Time Machine (`Ctrl+Shift+T`):** Automatic pre-action snapshots (HEAD + Index + Working Tree + untracked files) stored natively in Git's object DB with 1-click **Restore State**.
- **Block-Lego 3-Way Conflict Resolver & Visual Rebase Studio:** 3-way `Ours`/`Base`/`Theirs` Lego stacking pills, *"Why did this conflict?"* Blame Context Pills, drag-drop storyboard interactive rebase (`Pick`/`Reword`/`Squash`/`Fixup`/`Drop`), and **Visual Smart Hunk Absorb** (`fixup!`).
- **Worktree Orbit, Stacked Branches, Submodules & LFS:** 1-click worktree spawn/focus/prune + `tCosmos`/Explorer launch, local **Stacked Branch** detection + **Restack Cascade**, Submodules, and Git LFS inspection/pull.
- **Bisect Detective, Archaeology & Multi-Repo Exposé:** Binary-search `git bisect` UI, File Time-Slider & Blame Heatmap, Pickaxe (`-S`/`-G`) search, `.gitignore` Rule Debugger, Repo Bloat Radar, **Multi-Repo Exposé (`Ctrl+Shift+O`)** with batch fetch, `gh` PR badges, `Ctrl+K` Command Palette, Live Command Transparency Tape, and Git Doctor.

---

## 🔭 Architecture & Research Docs

- [Competitive Landscape & UX Research](docs/competitive-landscape-and-ux-research.md)
- [Product Vision, Creative UX & Architecture Plan](docs/gcosmos-product-and-architecture-plan.md)
- [ADR-001: Desktop Stack & Cross-Platform Architecture](docs/adr/ADR-001-stack-and-architecture.md)
- [ADR-002: Hybrid Git Engine (`gitoxide` + `git2` + Real `git` CLI) & Safety Layer](docs/adr/ADR-002-hybrid-git-engine-and-safety.md)

---

## 🚀 Quick Start (Windows)

```powershell
cd windows
cargo test --workspace --exclude gcosmos-desktop
cargo run -p gcosmos-probe -- doctor --repo D:\development\tCosmos

cd apps\desktop
npm install
npm run typecheck
npm test
npm run build
npm run tauri dev
```
