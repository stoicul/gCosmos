# gCosmos Workspace Rules

## Post-Fix Verification (`windows/`)
- Whenever you modify Rust crates or frontend code under `windows/`, verify before finishing:
  1. Rust workspace tests: `cd windows && cargo test --workspace --exclude gcosmos-desktop`
  2. Desktop frontend checks: `cd windows/apps/desktop && npm run typecheck && npm test && npm run build`
  3. Desktop Tauri binary check: `cd windows && cargo check -p gcosmos-desktop`
  4. Desktop release rebuild (so the user can test immediately): `cd windows/apps/desktop && npm run tauri build` (rebuilds `windows/target/release/gcosmos-desktop.exe` and the NSIS installer; if the `.exe` is currently running and locked, tell the user to close it rather than force-killing it).

## Git & Releases
- **Never** run `git commit`, `git push`, `git tag`, or create/publish a GitHub release unless the user explicitly asks to commit, push, or create a release.
- Leave changes in the local working tree and report only verified file paths, commands, and test outputs.
