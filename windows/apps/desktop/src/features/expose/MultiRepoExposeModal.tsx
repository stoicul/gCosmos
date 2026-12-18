import { useState } from "react";
import { CloudDownload, GitBranch, LayoutGrid, X } from "lucide-react";
import type { BatchFetchEntry, RepoSummary } from "../../bridge/types";
import { batchFetchRepos } from "../../bridge/gcosmosBridge";

export function MultiRepoExposeModal({
  repos,
  activeRepoPath,
  onSelectRepo,
  onClose,
}: {
  repos: RepoSummary[];
  activeRepoPath: string | null;
  onSelectRepo: (path: string) => void;
  onClose: () => void;
}) {
  const [fetching, setFetching] = useState(false);
  const [results, setResults] = useState<Record<string, BatchFetchEntry>>({});

  const runBatchFetch = async () => {
    setFetching(true);
    try {
      const list = await batchFetchRepos(repos.map((r) => r.rootPath));
      const map: Record<string, BatchFetchEntry> = {};
      for (const item of list) map[item.repoPath] = item;
      setResults(map);
    } finally {
      setFetching(false);
    }
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-card" style={{ width: "min(960px, 94vw)" }} onClick={(e) => e.stopPropagation()}>
        <div className="topbar" style={{ borderBottom: "1px solid var(--border-subtle)" }}>
          <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <LayoutGrid size={16} color="#FB923C" />
            <strong>Cosmos Multi-Repo Exposé</strong>
            <span className="badge badge-violet">{repos.length} repositories</span>
          </div>
          <div style={{ display: "flex", gap: 8 }}>
            <button className="btn btn-primary" disabled={fetching || repos.length === 0} onClick={() => void runBatchFetch()}>
              <CloudDownload size={14} /> {fetching ? "Fetching..." : "Fetch All Remotes"}
            </button>
            <button className="btn" onClick={onClose} aria-label="Close Multi-Repo Exposé" title="Close Multi-Repo Exposé">
              <X size={14} />
            </button>
          </div>
        </div>

        <div className="modal-body" style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill, minmax(250px, 1fr))", gap: 10 }}>
          {repos.map((repo) => {
            const isCurrent = repo.rootPath === activeRepoPath;
            const fetchRes = results[repo.rootPath];
            return (
              <div
                key={repo.rootPath}
                className="card"
                style={{
                  cursor: "pointer",
                  borderColor: isCurrent ? "var(--accent-coral)" : undefined,
                  display: "flex",
                  flexDirection: "column",
                  gap: 6,
                }}
                onClick={() => {
                  onSelectRepo(repo.rootPath);
                  onClose();
                }}
              >
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                  <strong>{repo.repoName}</strong>
                  <span className="badge badge-coral">
                    <GitBranch size={11} /> {repo.headRef ?? "detached"}
                  </span>
                </div>
                <div className="mono" style={{ fontSize: 10, color: "var(--text-muted)", overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                  {repo.rootPath}
                </div>
                <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                  <span className="badge">{repo.localBranches.length} branches</span>
                  <span className="badge">{repo.remotes.length} remotes</span>
                  {fetchRes && (
                    <span className={`badge ${fetchRes.ok ? "badge-emerald" : "badge-rose"}`}>
                      {fetchRes.ok ? "Fetched" : "Fetch err"}
                    </span>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}
