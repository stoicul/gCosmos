# gCosmos — macOS Native Edition

Native macOS Visual Git Observatory built with **Swift 5.9+**, **SwiftUI**, and **AppKit** (`macOS 13+`) with zero external Swift Package Manager dependencies.

## Features (v0.3.0 Parity with Windows)
- **Collapsible Projects Sidebar (`⌘B`), Project Tab Bar & Open PR Tabs:** Workspace repo scanner with branch/dirty/WT/PR badges, linked worktree tabs, `gh`/`glab` PR tabs with CI checks, file diffs, Checkout Branch, Open in Worktree Tab, and in-memory Dry-Run Merge.
- **Settings, Themes, Vibrancy & Ambient Modes (`⌘,`):** 15 presets (`Cosmos`, `Developer`, `macOS Classic`), custom accent swatches, surface opacity, macOS `NSVisualEffectView` vibrancy backdrop, per-project theme overrides (inherited by linked worktrees), `.gitconfig` Global/Local editor, and Winter Snowfall mode.
- **Living Commit Constellation (`⌘1`):** Deterministic multi-lane Bézier DAG with 3 Semantic Zoom Orbits (`Macro` Feature Capsules, `Standard` rails, `Micro` cards), commit filtering, and drag-drop `git merge-tree --write-tree` Ghost Previews.
- **Visual Diff & Smart Staging Lanes (`⌘2`):** Unified & Split diffs, syntax highlighting, intra-line word emphasis, Image Diff (Side-by-Side, Wipe Slider, Onion-Skin), Zen Diff Zoom (`⌘⇧Z`), hunk & line-level staging, Commit/Amend composer, Commit Buckets (atomic `GIT_INDEX_FILE`), and Quarantine shield (`Stage All Safe`).
- **Block-Lego 3-Way Conflict Resolver (`⌘3`) & Visual Rebase Studio (`⌘4`):** 2-marker & diff3 conflict parsing with Blame Context Pills, storyboard rebase (`Pick`/`Reword`/`Squash`/`Fixup`/`Drop`), and Visual Smart Hunk Absorb (`fixup!`).
- **Worktree Orbit, Stacks, Submodules & LFS (`⌘5`), Archaeology & Bisect (`⌘6`):** Worktree spawn/focus/prune + `tCosmos`/Terminal/iTerm2/Finder launch, Stacked Branch cascade rebase, Bisect Detective, File Time-Slider & Blame Heatmap, Pickaxe search, `.gitignore` debugger, Repo Bloat Radar, Visual Time Machine (`⌘⇧T`), Multi-Repo Exposé (`⌘⇧O`), Command Palette (`⌘K`), Command Transparency Tape, and Git Doctor.

## Build, Test & Install (on macOS)
```sh
cd macos
swift test
swift build
sh ./scripts/build_app.sh
sh ./scripts/install.sh
```
