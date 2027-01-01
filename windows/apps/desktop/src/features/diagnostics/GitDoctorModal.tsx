import { AlertTriangle, CheckCircle2, Info, X, XCircle } from "lucide-react";
import { Modal } from "../../components/Modal";
import type { CheckSeverity, DoctorReport } from "../../bridge/types";

function SeverityIcon({ severity }: { severity: CheckSeverity }) {
  switch (severity) {
    case "ok":
      return <CheckCircle2 size={16} color="var(--accent-emerald)" />;
    case "warn":
      return <AlertTriangle size={16} color="var(--accent-amber)" />;
    case "error":
      return <XCircle size={16} color="var(--accent-rose)" />;
    default:
      return <Info size={16} color="var(--accent-sky)" />;
  }
}

export function GitDoctorModal({
  report,
  onClose,
  onRefresh,
}: {
  report: DoctorReport | null;
  onClose: () => void;
  onRefresh: () => void;
}) {
  return (
    <Modal label="Git Doctor" onClose={onClose}>
        <div className="topbar" style={{ borderBottom: "1px solid var(--border-subtle)" }}>
          <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <strong>Git Doctor</strong>
            <span className="badge badge-coral">
              {report?.gitVersion ?? "Checking Git..."}
            </span>
          </div>
          <div style={{ display: "flex", gap: 8 }}>
            <button className="btn" onClick={onRefresh}>
              Re-check
            </button>
            <button className="btn" onClick={onClose} aria-label="Close Git Doctor" title="Close Git Doctor">
              <X size={14} />
            </button>
          </div>
        </div>

        <div className="modal-body">
          {!report ? (
            <div style={{ color: "var(--text-secondary)" }}>Running diagnostics...</div>
          ) : (
            <>
              <div className="card" style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
                <span className={`badge ${report.supportsMergeTree ? "badge-emerald" : "badge-rose"}`}>
                  merge-tree Dry-Run: {report.supportsMergeTree ? "Supported" : "Requires Git >= 2.38"}
                </span>
                <span className={`badge ${report.supportsUpdateRefs ? "badge-emerald" : "badge-rose"}`}>
                  --update-refs: {report.supportsUpdateRefs ? "Supported" : "Requires Git >= 2.38"}
                </span>
                {report.forgeClis.map((cli) => (
                  <span
                    key={cli.name}
                    className={`badge ${
                      cli.installed && cli.authenticated
                        ? "badge-violet"
                        : cli.installed
                        ? "badge-coral"
                        : ""
                    }`}
                  >
                    {cli.name}: {cli.installed ? (cli.authenticated ? "authenticated" : "installed") : "not found"}
                  </span>
                ))}
              </div>

              {report.checks.map((check) => (
                <div key={check.id} className="card" style={{ display: "flex", gap: 10, alignItems: "flex-start" }}>
                  <div style={{ marginTop: 2 }}>
                    <SeverityIcon severity={check.severity} />
                  </div>
                  <div style={{ flex: 1 }}>
                    <div style={{ display: "flex", justifyContent: "space-between", gap: 8 }}>
                      <strong>{check.title}</strong>
                      <span style={{ color: "var(--text-secondary)", fontSize: 12 }}>{check.summary}</span>
                    </div>
                    <div style={{ color: "var(--text-muted)", fontSize: 12, marginTop: 4 }}>{check.detail}</div>
                    {check.suggestion && (
                      <div style={{ color: "var(--accent-amber)", fontSize: 12, marginTop: 6 }}>
                        Suggestion: {check.suggestion}
                      </div>
                    )}
                  </div>
                </div>
              ))}
            </>
          )}
        </div>
    </Modal>
  );
}
