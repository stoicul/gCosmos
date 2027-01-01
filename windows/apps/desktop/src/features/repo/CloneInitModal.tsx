import { useState, type FormEvent } from "react";
import { FolderOpen, FolderPlus, GitFork, RefreshCw, X } from "lucide-react";
import { pickFolderDialog } from "../../bridge/gcosmosBridge";
import { Modal } from "../../components/Modal";
import { joinPath, repoNameFromUrl } from "./clonePath";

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
  /** Both resolve to an error message, or null when it worked. */
  onClone: (url: string, destination: string) => Promise<string | null>;
  onInit: (path: string) => Promise<string | null>;
}) {
  const [tab, setTab] = useState<"clone" | "init">("clone");
  const [url, setUrl] = useState("");
  const [parentDir, setParentDir] = useState(defaultParentDir);
  const [customDestination, setCustomDestination] = useState<string | null>(null);
  const [initPath, setInitPath] = useState(joinPath(defaultParentDir, "new-repo"));
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const repoName = repoNameFromUrl(url);
  const destination = customDestination ?? (repoName ? joinPath(parentDir, repoName) : "");
  const canSubmit =
    !busy &&
    !loading &&
    (tab === "clone" ? Boolean(url.trim() && destination.trim()) : Boolean(initPath.trim()));

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!canSubmit) return;
    setBusy(true);
    setError(null);
    const failure =
      tab === "clone"
        ? await onClone(url.trim(), destination.trim())
        : await onInit(initPath.trim());
    setBusy(false);
    setError(failure);
  };

  const browse = async () => {
    try {
      const chosen = await pickFolderDialog(parentDir);
      if (!chosen) return;
      if (tab === "clone") {
        setParentDir(chosen);
        setCustomDestination(null);
      } else {
        setInitPath(chosen);
      }
    } catch (err) {
      setError(String(err));
    }
  };

  return (
    <Modal label="Clone or initialize a repository" onClose={onClose} style={{ width: "min(560px, 92vw)" }}>
      <div className="topbar" style={{ borderBottom: "1px solid var(--border-subtle)" }}>
        <div style={{ display: "flex", gap: 8 }}>
          <button
            className={`btn ${tab === "clone" ? "btn-active" : ""}`}
            aria-pressed={tab === "clone"}
            disabled={busy}
            onClick={() => {
              setTab("clone");
              setError(null);
            }}
          >
            <GitFork size={14} /> Clone URL
          </button>
          <button
            className={`btn ${tab === "init" ? "btn-active" : ""}`}
            aria-pressed={tab === "init"}
            disabled={busy}
            onClick={() => {
              setTab("init");
              setError(null);
            }}
          >
            <FolderPlus size={14} /> Init Repository
          </button>
        </div>
        <button className="btn" onClick={onClose} aria-label="Close Clone / Init" title="Close">
          <X size={14} />
        </button>
      </div>

      <form className="modal-body" onSubmit={(e) => void submit(e)}>
        {tab === "clone" ? (
          <label className="field-label">
            Repository URL (HTTPS or SSH)
            <input
              className="repo-input"
              placeholder="https://github.com/owner/repo.git"
              value={url}
              disabled={busy}
              onChange={(e) => setUrl(e.target.value)}
              autoFocus
            />
          </label>
        ) : null}
        <div className="field-label">
          <label htmlFor="clone-init-folder">
            {tab === "clone" ? "Clone into this folder" : "Folder for the new repository (branch: main)"}
          </label>
          <div style={{ display: "flex", gap: 6 }}>
            <input
              id="clone-init-folder"
              className="repo-input"
              placeholder={tab === "clone" ? `${joinPath(parentDir, "repo-name")}` : undefined}
              value={tab === "clone" ? destination : initPath}
              disabled={busy}
              onChange={(e) =>
                tab === "clone" ? setCustomDestination(e.target.value) : setInitPath(e.target.value)
              }
            />
            <button type="button" className="btn" disabled={busy} onClick={() => void browse()}>
              <FolderOpen size={13} /> Browse
            </button>
          </div>
        </div>

        {error && (
          <div className="error-banner" style={{ margin: 0 }} role="alert">
            <span className="error-text">{error}</span>
          </div>
        )}
        {busy && tab === "clone" && (
          <div className="hint-text" role="status">
            Cloning {repoName ?? "the repository"}. Large repositories can take several minutes. You
            can close this window and the clone carries on.
          </div>
        )}

        <div style={{ display: "flex", justifyContent: "flex-end", gap: 8 }}>
          <button type="button" className="btn" onClick={onClose}>
            {busy ? "Close" : "Cancel"}
          </button>
          <button type="submit" className="btn btn-primary" disabled={!canSubmit}>
            {busy && <RefreshCw size={13} className="spin" />}
            {tab === "clone"
              ? busy
                ? "Cloning..."
                : "Clone & Open"
              : busy
                ? "Creating..."
                : "Initialize & Open"}
          </button>
        </div>
      </form>
    </Modal>
  );
}
