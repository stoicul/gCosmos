# Changelog

All notable changes to **gCosmos** are documented in this file.

## [Unreleased]

## [0.1.0] - 2026-12-16

### Phase 0 — Windows-First Foundation, Shared Rust Core & `gcosmos-probe`
- Added product vision, competitive UX research (14 Git/VCS tools), and ADRs ([ADR-001](docs/adr/ADR-001-stack-and-architecture.md), [ADR-002](docs/adr/ADR-002-hybrid-git-engine-and-safety.md)).
- Created Observatory `g` brand assets with a horizontal `0°` equatorial orbital disc (Solar Coral-Amber `#FB923C` + Cosmic Violet `#A855F7` on Dark Navy `#121726`) and Windows icon generator (`windows/scripts/generate_icons.ps1`).
- Built modular platform-neutral Rust workspace (`gcosmos-core`, `gcosmos-git-read` via pure-Rust `gix`, `gcosmos-git-cli` with `merge-tree` dry-run, bounded timeouts & `gh`/`glab` CLI detection, `gcosmos-graph`, `gcosmos-diagnostics`, and `gcosmos-probe` benchmark CLI).
- Scaffolded the Windows Tauri 2 + React 18 + TypeScript + Zustand desktop Observatory (`windows/apps/desktop`) with non-blocking async IPC commands, Living Constellation graph preview, Dry-Run Merge Simulator, Git Doctor modal, and Live Command Transparency Tape.
