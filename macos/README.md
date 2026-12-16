# gCosmos — macOS Native Edition

Native macOS Visual Git Observatory built with **Swift 5.9+**, **SwiftUI**, and **AppKit** (`macOS 13+`) with zero external Swift Package Manager dependencies.

## Features
- Translucent `NSVisualEffectView` sidebar vibrancy + Menu Bar quick-status companion
- Constellation commit graph, Working Tree staging & diff inspector, in-memory `git merge-tree --write-tree` dry-run previews
- Visual Time Machine snapshot capture/restore, Worktree Orbit, and Git Doctor (`gh` / `glab` / signing / git >= 2.38 checks)
- Designed to attach cleanly to the shared Rust `crates/` (`gcosmos-core`, `gcosmos-git-read`, `gcosmos-graph`, `gcosmos-snapshot`) via UniFFI XCFramework

## Build & Install (on macOS)
```sh
cd macos
swift build
sh ./scripts/build_app.sh
sh ./scripts/install.sh
```
