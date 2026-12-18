import { useState } from "react";
import { FolderPlus, GitFork, X } from "lucide-react";

export function CloneInitModal({
  defaultParentDir,
  loading,
  onClose,
  onClone,
  onInit,
}: {
  defaultParentDir: string;
  loading: boolean;
  onClose: () => void;
  onClone: (url: string, destination: string) => Promise<void>;
  onInit: (path: string) => Promise<void>;
}) {
  const [tab, setTab] = useState<"clone" | "init">("clone");
  const [url, setUrl] = useState("");
  const [destination, setDestination] = useState(`${defaultParentDir}\\my-repo`);
  const [initPath, setInitPath] = useState(`${defaultParentDir}\\new-repo`);

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div
        className="modal-card"
        style={{ width: "min(520px, 92vw)" }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="topbar" style={{ borderBottom: "1px solid var(--border-subtle)" }}>
          <div style={{ display: "flex", gap: 8 }}>
            <button
              className={`btn ${tab === "clone" ? "btn-primary" : ""}`}
              onClick={() => setTab("clone")}
            >
              <GitFork size={14} /> Clone URL
            </button>
            <button
              className={`btn ${tab === "init" ? "btn-primary" : ""}`}
              onClick={() => setTab("init")}
            >
              <FolderPlus size={14} /> Init Repository
            </button>
          </div>
          <button className="btn" onClick={onClose} aria-label="Close Clone / Init" title="Close Clone / Init">
            <X size={14} />
          </button>
        </div>

        <div className="modal-body">
          {tab === "clone" ? (
            <>
              <label className="field-label">
                Repository URL (HTTPS or SSH)
                <input
                  className="repo-input"
                  placeholder="https://github.com/owner/repo.git"
                  value={url}
                  onChange={(e) => setUrl(e.target.value)}
                />
              </label>
              <label className="field-label">
                Local Destination Folder
                <input
                  className="repo-input"
                  value={destination}
                  onChange={(e) => setDestination(e.target.value)}
                />
              </label>
              <div style={{ display: "flex", justifyContent: "flex-end", gap: 8 }}>
                <button className="btn" onClick={onClose}>
                  Cancel
                </button>
                <button
                  className="btn btn-primary"
                  disabled={!url.trim() || !destination.trim() || loading}
                  onClick={() => void onClone(url.trim(), destination.trim())}
                >
                  Clone & Open
                </button>
              </div>
            </>
          ) : (
            <>
              <label className="field-label">
                New Repository Directory (`git init -b main`)
                <input
                  className="repo-input"
                  value={initPath}
                  onChange={(e) => setInitPath(e.target.value)}
                />
              </label>
              <div style={{ display: "flex", justifyContent: "flex-end", gap: 8 }}>
                <button className="btn" onClick={onClose}>
                  Cancel
                </button>
                <button
                  className="btn btn-primary"
                  disabled={!initPath.trim() || loading}
                  onClick={() => void onInit(initPath.trim())}
                >
                  Initialize & Open
                </button>
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
