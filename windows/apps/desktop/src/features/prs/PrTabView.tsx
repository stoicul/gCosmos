import React, { useEffect, useRef, useState } from "react";
import {
  AlertCircle,
  CheckCircle2,
  Clock,
  ExternalLink,
  FileDiff as FileDiffIcon,
  GitBranch,
  GitMerge,
  GitPullRequest,
  Layers,
  RefreshCw,
} from "lucide-react";
import { clickable } from "../../components/a11y";
import type { DryRunPreview, ForgePullRequest } from "../../bridge/types";
import {
  checkoutPr,
  dryRunMerge,
  getPrFileDiff,
  openExternalApp,
  openPrWorktree,
} from "../../bridge/gcosmosBridge";
import { useAppStore } from "../../stores/appStore";
import { DiffViewer } from "../diff/DiffViewer";

function renderCheckIcon(conclusion: string, status: string) {
  const tok = (conclusion || status).toUpperCase();
  if (tok.includes("FAIL") || tok.includes("ERROR") || tok.includes("CANCEL")) {
    return <AlertCircle size={13} color="var(--accent-rose)" />;
  }
  if (tok.includes("SUCCESS") || tok.includes("NEUTRAL") || tok.includes("SKIP")) {
    return <CheckCircle2 size={13} color="var(--accent-emerald)" />;
  }
  return <Clock size={13} color="var(--accent-amber)" />;
}

export const PrTabView: React.FC<{
  projectRoot: string;
  prSummary: ForgePullRequest | null;
  onRefreshPr: (prNumber: number) => void;
  onAfterCheckout: () => Promise<void>;
  onAfterWorktreeCreated: (worktreePath: string) => Promise<void>;
}> = ({
  projectRoot,
  prSummary,
  onRefreshPr,
  onAfterCheckout,
  onAfterWorktreeCreated,
}) => {
  const activePrDetail = useAppStore((s) => s.activePrDetail);
  const activePrFileDiff = useAppStore((s) => s.activePrFileDiff);
  const prDetailLoading = useAppStore((s) => s.prDetailLoading);
  const diffViewMode = useAppStore((s) => s.diffViewMode);
  const zenDiff = useAppStore((s) => s.zenDiff);

  const setActivePrFileDiff = useAppStore((s) => s.setActivePrFileDiff);
  const setDiffViewMode = useAppStore((s) => s.setDiffViewMode);
  const toggleZenDiff = useAppStore((s) => s.toggleZenDiff);
  const appendCommandEvent = useAppStore((s) => s.appendCommandEvent);
  const showToast = useAppStore((s) => s.showToast);
  const setError = useAppStore((s) => s.setError);

  const [selectedFile, setSelectedFile] = useState<string | null>(null);
  const [diffLoading, setDiffLoading] = useState(false);
  const [actionBusy, setActionBusy] = useState(false);
  const [prDryRun, setPrDryRun] = useState<DryRunPreview | null>(null);

  const pr = activePrDetail?.pr ?? prSummary;
  const files = activePrDetail?.files ?? [];
  const checks = activePrDetail?.checks ?? [];

  useEffect(() => {
    setPrDryRun(null);
    const first = files[0]?.path ?? null;
    setSelectedFile(first);
  }, [activePrDetail]);

  const fileRequestRef = useRef(0);
  useEffect(() => {
    fileRequestRef.current += 1;
    setDiffLoading(false);
  }, [projectRoot, pr?.number]);

  const handleSelectFile = async (filePath: string) => {
    if (!pr) return;
    const request = ++fileRequestRef.current;
    setSelectedFile(filePath);
    setDiffLoading(true);
    try {
      const res = await getPrFileDiff(projectRoot, pr.number, filePath);
      if (request === fileRequestRef.current) setActivePrFileDiff(res.diff, res.commandEvent);
    } catch (err) {
      if (request === fileRequestRef.current) {
        setActivePrFileDiff(null);
        setError(String(err));
      }
    } finally {
      if (request === fileRequestRef.current) setDiffLoading(false);
    }
  };

  if (!pr) {
    return (
      <div className="pr-empty-state">
        Select an open PR tab or click Refresh PRs to inspect pull request changes.
      </div>
    );
  }

  const handleCheckout = async () => {
    setActionBusy(true);
    try {
      const res = await checkoutPr(projectRoot, pr.number, pr.headRef);
      appendCommandEvent(res.commandEvent);
      showToast("success", res.summary);
      await onAfterCheckout();
    } catch (err) {
      setError(String(err));
    } finally {
      setActionBusy(false);
    }
  };

  const handleOpenInWorktree = async () => {
    setActionBusy(true);
    const targetWtPath = `${projectRoot}-pr-${pr.number}`;
    try {
      const res = await openPrWorktree(projectRoot, pr.number, pr.headRef, targetWtPath);
      appendCommandEvent(res.commandEvent);
      showToast("success", res.summary);
      await onAfterWorktreeCreated(targetWtPath);
    } catch (err) {
      setError(String(err));
    } finally {
      setActionBusy(false);
    }
  };

  const handleDryRunMerge = async () => {
    if (!pr.baseRef || !pr.headRef) return;
    setActionBusy(true);
    try {
      const res = await dryRunMerge(projectRoot, pr.baseRef, pr.headRef);
      appendCommandEvent(res.commandEvent);
      setPrDryRun(res.preview);
    } catch (err) {
      setError(String(err));
    } finally {
      setActionBusy(false);
    }
  };

  return (
    <div className="pr-view-layout">
      <div className="pr-header-card">
        <div className="pr-header-top">
          <div style={{ display: "flex", alignItems: "center", gap: 8, minWidth: 0, flexWrap: "wrap" }}>
            <GitPullRequest size={17} color="var(--accent-emerald)" />
            <strong style={{ fontSize: 15 }}>
              #{pr.number} {pr.title}
            </strong>
            <span className={`badge ${pr.isDraft ? "badge-violet" : "badge-emerald"}`}>
              {pr.isDraft ? "DRAFT" : pr.state}
            </span>
            {pr.reviewDecision && (
              <span className="badge badge-coral">{pr.reviewDecision}</span>
            )}
          </div>

          <div style={{ display: "flex", alignItems: "center", gap: 6, flexWrap: "wrap" }}>
            <button
              className="btn btn-primary"
              disabled={actionBusy}
              onClick={() => void handleCheckout()}
              title="Checkout this PR branch in the main repository"
            >
              <GitBranch size={13} /> Checkout Branch
            </button>
            <button
              className="btn"
              disabled={actionBusy}
              onClick={() => void handleOpenInWorktree()}
              title={`Create & open ${projectRoot}-pr-${pr.number} as a Worktree tab`}
            >
              <Layers size={13} color="var(--accent-violet)" /> Open in Worktree Tab
            </button>
            {pr.baseRef && pr.headRef && (
              <button
                className="btn"
                disabled={actionBusy}
                onClick={() => void handleDryRunMerge()}
                title="Simulate merge against base branch in memory"
              >
                <GitMerge size={13} /> Dry-Run Merge
              </button>
            )}
            {pr.url && (
              <button
                className="btn"
                onClick={() => void openExternalApp(pr.url, "url").catch((e) => setError(String(e)))}
                title="Open PR in browser"
              >
                <ExternalLink size={13} /> Browser
              </button>
            )}
            <button
              className="btn"
              disabled={prDetailLoading}
              onClick={() => onRefreshPr(pr.number)}
              title="Reload PR details & diff"
              aria-label="Reload pull request"
            >
              <RefreshCw size={13} className={prDetailLoading ? "spin" : undefined} />
            </button>
          </div>
        </div>

        <div className="pr-header-meta">
          <span>
            Author: <strong>@{pr.author || "unknown"}</strong>
          </span>
          <span className="mono">
            {pr.headRef} → {pr.baseRef || "main"}
          </span>
          <span className="mono">
            <span style={{ color: "var(--accent-emerald)" }}>+{pr.additions ?? 0}</span>{" "}
            <span style={{ color: "var(--accent-rose)" }}>-{pr.deletions ?? 0}</span>{" "}
            ({pr.changedFiles ?? files.length} files)
          </span>
          {prDryRun && (
            <span
              className={`badge ${
                prDryRun.outcome.kind === "cleanMerge" ? "badge-emerald" : "badge-rose"
              }`}
            >
              {prDryRun.outcome.kind === "cleanMerge"
                ? `Clean Merge (${prDryRun.durationMs}ms)`
                : prDryRun.outcome.kind === "conflicts"
                  ? `${prDryRun.outcome.conflictedPaths.length} Conflicts`
                  : prDryRun.outcome.kind === "error"
                    ? prDryRun.outcome.message
                    : prDryRun.outcome.reason}
            </span>
          )}
        </div>
      </div>

      <div className={`pr-body-split ${zenDiff ? "zen" : ""}`}>
        {!zenDiff && (
          <aside className="pr-sidebar-pane">
            {pr.body && (
              <div className="card">
                <div className="section-header">Description</div>
                <div className="pr-body-text">{pr.body}</div>
              </div>
            )}

            <div className="card">
              <div className="section-header">
                <span>Checks ({checks.length})</span>
                <span className="badge">{pr.checksState}</span>
              </div>
              {checks.length === 0 ? (
                <div className="muted-empty">No CI checks reported for this PR.</div>
              ) : (
                <div className="pr-checks-list">
                  {checks.map((chk, idx) => (
                    <div key={`${chk.name}-${idx}`} className="pr-check-row">
                      <span style={{ display: "flex", alignItems: "center", gap: 6, minWidth: 0 }}>
                        {renderCheckIcon(chk.conclusion, chk.status)}
                        <span className="file-label">{chk.name}</span>
                      </span>
                      <span className="badge">{chk.conclusion || chk.status || "pending"}</span>
                    </div>
                  ))}
                </div>
              )}
            </div>

            <div className="card" style={{ flex: 1, minHeight: 140, display: "flex", flexDirection: "column" }}>
              <div className="section-header">
                <span>Changed Files ({files.length})</span>
              </div>
              {prDetailLoading && files.length === 0 ? (
                <div className="muted-empty">Loading PR files...</div>
              ) : files.length === 0 ? (
                <div className="muted-empty">No changed files loaded (ensure `gh` CLI is authenticated).</div>
              ) : (
                <div style={{ overflowY: "auto", display: "flex", flexDirection: "column", gap: 2 }}>
                  {files.map((f) => (
                    <div
                      key={f.path}
                      className={`list-item ${selectedFile === f.path ? "active" : ""}`}
                      {...clickable(() => void handleSelectFile(f.path))}
                    >
                      <span className="mono file-label" style={{ display: "flex", alignItems: "center", gap: 5 }}>
                        <FileDiffIcon size={11} /> {f.path}
                      </span>
                      <span className="mono" style={{ fontSize: 11, flexShrink: 0 }}>
                        <span style={{ color: "var(--accent-emerald)" }}>+{f.additions}</span>{" "}
                        <span style={{ color: "var(--accent-rose)" }}>-{f.deletions}</span>
                      </span>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </aside>
        )}

        <div className="pr-diff-pane">
          {diffLoading ? (
            <div className="diff-viewer" style={{ padding: 24, color: "var(--text-secondary)" }}>
              Loading PR diff...
            </div>
          ) : (
            <DiffViewer
              diff={activePrFileDiff}
              mode={diffViewMode}
              zenDiff={zenDiff}
              canStage={false}
              onModeChange={setDiffViewMode}
              onToggleZen={toggleZenDiff}
            />
          )}
        </div>
      </div>
    </div>
  );
};
