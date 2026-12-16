# ADR-001: Desktop Stack & Cross-Platform Architecture

- **Status:** Accepted (Option A — Windows-First Rollout)
- **Date:** 2026-12-16
- **Context:** Sibling Cosmos Suite apps (`LocalCosmos` and `tCosmos`) target both macOS and Windows as local-first, low-footprint, high-craft developer tools. Unlike `tCosmos` (which needs platform-specific PTY engines: POSIX `openpty` + CoreGraphics VT100 vs Win32 ConPTY), **gCosmos** reads `.git` object databases and orchestrates `git`—making core engine sharing across macOS and Windows uniquely high-leverage.

---

## Considered Options

### Option A: Cosmos Suite Dual-Native UI + Shared Rust Core (`UniFFI` on macOS, `Tauri 2` on Windows) — *Recommended for Maximum Native Feel*
- **macOS (`macos/`):** Swift 5.9+ / SwiftUI + AppKit (`NSVisualEffectView`, native menu bar popover, CoreGraphics/Metal Constellation canvas), binding directly into the shared Rust core crates (`gcosmos-core`, `gcosmos-git-read`, `gcosmos-graph`, `gcosmos-snapshot`) via Mozilla **UniFFI** (static XCFramework).
- **Windows (`windows/`):** Tauri 2 (system WebView2 + Win32 DWM Mica/Acrylic + system tray) + React 18 + TypeScript + Zustand + HTML5 Canvas/WebGL, calling the exact same Rust `crates/` workspace via typed Tauri IPC.
- **Pros:**
  - Matches `LocalCosmos` and `tCosmos` repository layout (`macos/` + `windows/`) and achieves true 1st-class OS ergonomics on macOS (sub-90 MB RAM, authentic ProMotion scrolling, SF Symbols, native drag-and-drop).
  - Sharing the Rust core eliminates duplicating complex Git algorithms (topological rail layout, `merge-tree` Ghost Preview simulation, Time Machine snapshots, Smart Hunk Absorb lineage tracing, `.git` watchers).
- **Cons:**
  - Interactive visual canvases (Constellation Graph, Block-Lego 3-Way Resolver, Visual Rebase Studio, Image Wipe Diff) must still be built twice: once in SwiftUI/AppKit/CoreGraphics and once in React/Canvas.

### Option B: Unified Tauri 2 + Rust Across Both macOS and Windows — *Fastest Visual Feature Parity*
- **Both Platforms:** Single Rust core (`crates/`) + single React/TypeScript/Canvas UI rendered via `WKWebView` on macOS and `WebView2` on Windows, with thin OS-native adapters (`NSVisualEffectView` vibrancy + menu bar on macOS; DWM Acrylic/Mica + system tray on Windows).
- **Pros:**
  - Build every creative visual interaction *once* (Ghost Previews, Smart Staging Lanes, Block-Lego Resolver, Bloat Treemap, Bisect Timeline) with instant macOS & Windows feature parity.
  - Still delivers ~15–25 MB bundles and far lower RAM than Electron (no bundled Chromium or Node.js).
- **Cons:**
  - `WKWebView` vs `WebView2` rendering quirks require cross-OS visual QA; slightly less authentic macOS AppKit feel than pure Swift (though GitButler proves Tauri+Rust works well for modern Git GUIs).

### Option C: Electron + Node.js — *Rejected*
- Bundles Chromium (~150–200 MB) and Node.js, typically consuming 350–650+ MB idle RAM. Conflicts directly with Cosmos Suite performance, battery, and native-craft principles.

---

## Decision Summary & Trade-Off Matrix

| Criterion | Option A: Dual-Native + Shared Rust Core | Option B: Unified Tauri 2 + Rust | Option C: Electron |
| :--- | :--- | :--- | :--- |
| **macOS Native Craft & Memory** | Excellent (`< 90 MB` RAM, SwiftUI/AppKit) | Very Good (`~130 MB`, `WKWebView`) | Poor (`400+ MB` idle) |
| **Windows Native Craft & Memory** | Very Good (`< 160 MB`, Tauri 2 + Mica) | Very Good (`< 160 MB`, Tauri 2 + Mica) | Poor (`400+ MB` idle) |
| **Git Engine Code Reuse** | 100% shared Rust core (via UniFFI) | 100% shared Rust core | JS/Node rewrite or native N-API |
| **Visual Canvas Implementation Effort** | 2x (Swift CoreGraphics + React Canvas) | 1x (React Canvas/WebGL) | 1x (React Canvas) |
| **Consistency with `lCosmos` / `tCosmos`** | Exact `macos/` + `windows/` parity | Deviates to single frontend | Deviates completely |

**Final Decision:** Adopt **Option A** — Cosmos Suite Dual-Native UI (`windows/` Tauri 2 + React + TS first, followed by `macos/` Swift/SwiftUI/AppKit) backed by a **100% shared, platform-neutral Rust core (`crates/`)** exposed to macOS via UniFFI and to Windows via Tauri IPC. This preserves `LocalCosmos` and `tCosmos` dual-native standards while ensuring graph layout, dry-run simulation, Time Machine snapshots, and Git logic are implemented once.

---

## Feasibility Gate (Phase 0)

Before writing full UI views:
1. Benchmark `gix` + `git2` + `git` CLI on a 50,000+ commit repository via `gcosmos-probe`.
2. Verify `git merge-tree --write-tree` preview latency (`< 80 ms` target) and virtualized 60/120fps scrolling of 50,000 graph nodes in the target UI canvas.
3. Validate UniFFI static library build ergonomics on macOS (if Option A is confirmed).
