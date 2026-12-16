import { useEffect, useMemo, useState } from "react";
import {
  Activity,
  FolderOpen,
  GitBranch,
  GitMerge,
  RefreshCw,
  ShieldCheck,
  Sparkles,
  Tag,
} from "lucide-react";
import { BrandLogo } from "./components/BrandLogo";
import { ConstellationGraph } from "./features/constellation/ConstellationGraph";
import { CommandTape } from "./features/diagnostics/CommandTape";
import { GitDoctorModal } from "./features/diagnostics/GitDoctorModal";
import {
  dryRunMerge,
  openRepoObservatory,
  runGitDoctor,
  scanWorkspaceRepos,
} from "./bridge/gcosmosBridge";
import { useAppStore } from "./stores/appStore";

export function App() {
  const {
    workspacePath,
    repoInput,
    workspaceRepos,
    summary,
    layout,
    workingTree,
    selectedCommitOid,
    dryRunPreview,
    doctorReport,
    doctorOpen,
    tapeExpanded,
    commandEvents,
    loading,
    error,
    setRepoInput,
    setWorkspaceRepos,
    setObservatoryData,
    selectCommit,
    setDryRunPreview,
    setDoctorReport,
    setDoctorOpen,
    toggleTape,
    setLoading,
    setError,
  } = useAppStore();

  const [baseRef, setBaseRef] = useState("HEAD");
  const [headRef, setHeadRef] = useState("HEAD");

  const selectedRow = useMemo(
    () => layout?.rows.find((r) => r.commit.oid === selectedCommitOid) ?? null,
    [layout, selectedCommitOid]
  );

  const loadRepo = async (targetPath: string) => {
    setLoading(true);
    setError(null);
    try {
      const payload = await openRepoObservatory(targetPath, 250);
      setObservatoryData(
        payload.summary,
        payload.layout,
        payload.workingTree,
        payload.commandEvents
      );
      setRepoInput(payload.summary.rootPath);
      const headBranch = payload.summary.headRef ?? "HEAD";
      const secondBranch =
        payload.summary.localBranches.find((b) => b.name !== headBranch)?.name ?? headBranch;
      setBaseRef(headBranch);
      setHeadRef(secondBranch);
    } catch (err) {
      setError(String(err));
    } finally {
      setLoading(false);
    }
  };

  const refreshDoctor = async (repoPath?: string) => {
    try {
      const report = await runGitDoctor(repoPath);
      setDoctorReport(report);
    } catch (err) {
      setError(String(err));
    }
  };

  useEffect(() => {
    scanWorkspaceRepos(workspacePath)
      .then((repos) => {
        setWorkspaceRepos(repos);
        const preferred =
          repos.find((r) => r.rootPath.toLowerCase() === repoInput.toLowerCase()) ??
          repos[0];
        if (preferred) {
          void loadRepo(preferred.rootPath);
        } else {
          void loadRepo(repoInput);
        }
      })
      .catch(() => {
        void loadRepo(repoInput);
      });
  }, []);

  const handleDryRun = async () => {
    if (!summary) return;
    setLoading(true);
    try {
      const res = await dryRunMerge(summary.rootPath, baseRef, headRef);
      setDryRunPreview(res.preview, res.commandEvent);
    } catch (err) {
      setError(String(err));
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="app-shell">
      {/* Top Toolbar */}
      <header className="topbar">
        <div className="brand-group">
          <BrandLogo size={28} />
          <div>
            <div className="brand-title">gCosmos</div>
            <div className="brand-subtitle">Visual Git Observatory · Phase 0</div>
          </div>
        </div>

        <form
          className="repo-bar"
          onSubmit={(e) => {
            e.preventDefault();
            void loadRepo(repoInput);
          }}
        >
          <input
            className="repo-input"
            value={repoInput}
            onChange={(e) => setRepoInput(e.target.value)}
            placeholder="Enter local Git repository path..."
          />
          <button className="btn btn-primary" type="submit" disabled={loading}>
            <FolderOpen size={14} />
            Open Repo
          </button>
          <button
            className="btn"
            type="button"
            onClick={() => summary && void loadRepo(summary.rootPath)}
            disabled={!summary || loading}
            title="Refresh repository"
          >
            <RefreshCw size={14} />
          </button>
        </form>

        <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
          {summary && (
            <span className="badge badge-coral">
              <GitBranch size={12} />
              {summary.headRef ?? "detached"}
            </span>
          )}
          <button
            className="btn"
            onClick={() => {
              setDoctorOpen(true);
              void refreshDoctor(summary?.rootPath);
            }}
          >
            <ShieldCheck size={14} color="#34D399" />
            Git Doctor
          </button>
        </div>
      </header>

      {error && <div className="error-banner">{error}</div>}

      {/* Three-Pane Observatory Workspace */}
      <div className="main-workspace">
        {/* Left Sidebar */}
        <aside className="sidebar">
          <div>
            <div className="section-header">
              <span>Cosmos Workspace ({workspaceRepos.length})</span>
            </div>
            <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
              {workspaceRepos.map((repo) => (
                <div
                  key={repo.rootPath}
                  className={`list-item ${summary?.rootPath === repo.rootPath ? "active" : ""}`}
                  onClick={() => void loadRepo(repo.rootPath)}
                >
                  <span style={{ overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                    {repo.repoName}
                  </span>
                  <span className="badge">{repo.headRef ?? "repo"}</span>
                </div>
              ))}
            </div>
          </div>

          <div>
            <div className="section-header">
              <span>Working Tree ({workingTree.length})</span>
            </div>
            <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
              {workingTree.length === 0 ? (
                <div style={{ color: "var(--text-muted)", fontSize: 12, padding: "2px 6px" }}>
                  Clean working tree
                </div>
              ) : (
                workingTree.slice(0, 25).map((file) => (
                  <div key={`${file.staged}-${file.path}`} className="list-item">
                    <span className="mono" style={{ fontSize: 11, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                      {file.path}
                    </span>
                    <span className={`badge ${file.staged ? "badge-emerald" : "badge-coral"}`}>
                      {file.staged ? "staged" : file.status}
                    </span>
                  </div>
                ))
              )}
            </div>
          </div>

          <div>
            <div className="section-header">
              <span>Local Branches ({summary?.localBranches.length ?? 0})</span>
            </div>
            <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
              {(summary?.localBranches ?? []).map((b) => (
                <div key={b.fullName} className={`list-item ${b.isHead ? "active" : ""}`}>
                  <span style={{ display: "flex", alignItems: "center", gap: 6, overflow: "hidden", textOverflow: "ellipsis" }}>
                    <GitBranch size={12} />
                    {b.name}
                  </span>
                  {b.isHead && <span className="badge badge-coral">HEAD</span>}
                </div>
              ))}
            </div>
          </div>

          {(summary?.tags.length ?? 0) > 0 && (
            <div>
              <div className="section-header">
                <span>Tags ({summary?.tags.length ?? 0})</span>
              </div>
              <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                {(summary?.tags ?? []).slice(0, 12).map((t) => (
                  <div key={t.name} className="list-item">
                    <span style={{ display: "flex", alignItems: "center", gap: 6 }}>
                      <Tag size={12} />
                      {t.name}
                    </span>
                  </div>
                ))}
              </div>
            </div>
          )}
        </aside>

        {/* Center Living Constellation Graph */}
        <main className="canvas-pane">
          <div className="canvas-toolbar">
            <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
              <Activity size={14} color="#FB923C" />
              <strong>Living Commit Constellation</strong>
              {layout && (
                <span className="badge badge-violet">
                  {layout.rows.length} commits · {layout.maxLanes} lanes
                </span>
              )}
            </div>
            <span style={{ color: "var(--text-muted)", fontSize: 11 }}>
              Powered by pure-Rust gix rev-walk
            </span>
          </div>

          <div className="graph-scroll">
            {layout ? (
              <ConstellationGraph
                layout={layout}
                selectedOid={selectedCommitOid}
                onSelect={selectCommit}
              />
            ) : loading ? (
              <div style={{ padding: 24, color: "var(--accent-coral)" }}>
                Loading repository constellation...
              </div>
            ) : (
              <div style={{ padding: 24, color: "var(--text-muted)" }}>
                Open a local repository to render the Living Constellation.
              </div>
            )}
          </div>
        </main>

        {/* Right Inspector + Dry-Run Simulator */}
        <aside className="inspector">
          <div>
            <div className="section-header">
              <span>Commit Inspector</span>
            </div>
            {selectedRow ? (
              <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
                <div style={{ fontWeight: 700, fontSize: 13 }}>{selectedRow.commit.summary}</div>
                <div className="mono" style={{ fontSize: 11, color: "var(--accent-coral)" }}>
                  {selectedRow.commit.oid}
                </div>
                <div style={{ fontSize: 12, color: "var(--text-secondary)" }}>
                  Author: {selectedRow.commit.authorName} &lt;{selectedRow.commit.authorEmail}&gt;
                </div>
                <div style={{ fontSize: 11, color: "var(--text-muted)" }}>
                  Timestamp: {new Date(selectedRow.commit.timestampEpoch * 1000).toLocaleString()}
                </div>
                <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                  <span className="badge">Lane {selectedRow.lane}</span>
                  <span className="badge">{selectedRow.commit.parents.length} parents</span>
                </div>
              </div>
            ) : (
              <div className="card" style={{ color: "var(--text-muted)" }}>
                Select a commit node to inspect details.
              </div>
            )}
          </div>

          <div>
            <div className="section-header">
              <span>In-Memory Dry-Run Simulator</span>
              <Sparkles size={12} color="#A855F7" />
            </div>
            <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
              <div style={{ fontSize: 12, color: "var(--text-secondary)" }}>
                Simulates <span className="mono">git merge-tree --write-tree</span> without touching working tree files.
              </div>
              <label style={{ fontSize: 11, color: "var(--text-muted)" }}>
                Base Ref
                <input
                  className="repo-input"
                  style={{ width: "100%", marginTop: 4 }}
                  value={baseRef}
                  onChange={(e) => setBaseRef(e.target.value)}
                />
              </label>
              <label style={{ fontSize: 11, color: "var(--text-muted)" }}>
                Merge Ref
                <input
                  className="repo-input"
                  style={{ width: "100%", marginTop: 4 }}
                  value={headRef}
                  onChange={(e) => setHeadRef(e.target.value)}
                />
              </label>
              <button className="btn btn-primary" onClick={() => void handleDryRun()} disabled={!summary || loading}>
                <GitMerge size={14} />
                Simulate Merge Preview
              </button>

              {dryRunPreview && (
                <div
                  style={{
                    marginTop: 4,
                    padding: 8,
                    borderRadius: 8,
                    background: "var(--bg-obsidian)",
                    border: "1px solid var(--border-subtle)",
                    fontSize: 12,
                  }}
                >
                  {dryRunPreview.outcome.kind === "cleanMerge" && (
                    <div style={{ color: "var(--accent-emerald)" }}>
                      Clean merge ({dryRunPreview.durationMs}ms) · tree{" "}
                      <span className="mono">{dryRunPreview.outcome.treeOid.slice(0, 10)}</span>
                    </div>
                  )}
                  {dryRunPreview.outcome.kind === "conflicts" && (
                    <div style={{ color: "#FDA4AF" }}>
                      {dryRunPreview.outcome.conflictedPaths.length} conflicts detected (
                      {dryRunPreview.durationMs}ms):{" "}
                      <span className="mono">
                        {dryRunPreview.outcome.conflictedPaths.join(", ")}
                      </span>
                    </div>
                  )}
                  {dryRunPreview.outcome.kind === "unsupported" && (
                    <div style={{ color: "var(--accent-amber)" }}>{dryRunPreview.outcome.reason}</div>
                  )}
                  {dryRunPreview.outcome.kind === "error" && (
                    <div style={{ color: "#FDA4AF" }}>{dryRunPreview.outcome.message}</div>
                  )}
                </div>
              )}
            </div>
          </div>
        </aside>
      </div>

      {/* Collapsible Live Command Transparency Tape */}
      <CommandTape events={commandEvents} expanded={tapeExpanded} onToggle={toggleTape} />

      {doctorOpen && (
        <GitDoctorModal
          report={doctorReport}
          onClose={() => setDoctorOpen(false)}
          onRefresh={() => void refreshDoctor(summary?.rootPath)}
        />
      )}
    </div>
  );
}

export default App;
