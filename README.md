# 🪐 gCosmos

**gCosmos** is a fast, local-first, intensely visual desktop Git observatory and workbench engineered to make *every* Git workflow obvious, creatively faster than the CLI, and fearlessly reversible — built on **100% standard `.git` repositories**.

Part of the **Cosmos Suite** alongside [`LocalCosmos`](../LocalCosmos) (ports & processes) and [`tCosmos`](../tCosmos) (native terminal manager).

## 💻 Platforms (Option A: Dual-Native + Shared Rust Core)

- **[Windows](./windows)** *(Active — Phase 0)*: Tauri 2 (WebView2) + React 18 + TypeScript + Zustand backed by a modular, platform-neutral Rust core (`gix` pure-Rust reads + safe arg-array `git` CLI mutations).
- **macOS (`macos/`)** *(Planned)*: Native Swift + SwiftUI + AppKit (`NSVisualEffectView`, CoreGraphics/Metal) binding into the exact same shared Rust core via UniFFI.

---

## 🔭 Architecture & Research Docs

- [Competitive Landscape & UX Research](docs/competitive-landscape-and-ux-research.md)
- [Product Vision, Creative UX & Architecture Plan](docs/gcosmos-product-and-architecture-plan.md)
- [ADR-001: Desktop Stack & Cross-Platform Architecture](docs/adr/ADR-001-stack-and-architecture.md)
- [ADR-002: Hybrid Git Engine (`gitoxide` + `git2` + Real `git` CLI) & Safety Layer](docs/adr/ADR-002-hybrid-git-engine-and-safety.md)

---

## 🚀 Phase 0 Quick Start (Windows)

### 1. Generate Desktop Icons
```powershell
powershell -ExecutionPolicy Bypass -File .\windows\scripts\generate_icons.ps1
```

### 2. Run Rust Core Tests & `gcosmos-probe` Benchmarks
```powershell
cd windows
cargo test --workspace --exclude gcosmos-desktop
cargo run -p gcosmos-probe -- doctor --repo D:\development\tCosmos
cargo run -p gcosmos-probe -- bench --repo D:\development\tCosmos --limit 500
```

### 3. Run Desktop Observatory (Dev / Build)
```powershell
cd windows\apps\desktop
npm install
npm run typecheck
npm test
npm run build
npm run tauri dev
```
