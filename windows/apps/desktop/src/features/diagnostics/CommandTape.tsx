import { ChevronDown, ChevronUp, Copy, Terminal } from "lucide-react";
import { clickable } from "../../components/a11y";
import type { GitCommandEvent } from "../../bridge/types";

export function CommandTape({
  events,
  expanded,
  onToggle,
}: {
  events: GitCommandEvent[];
  expanded: boolean;
  onToggle: () => void;
}) {
  const latest = events[0];

  const copyCli = (ev: GitCommandEvent) => {
    const cmd = `${ev.program} ${ev.argsRedacted.join(" ")}`;
    navigator.clipboard?.writeText(cmd).catch(() => {});
  };

  return (
    <div className="command-tape">
      <div className="command-tape-bar" {...clickable(onToggle)} aria-expanded={expanded}>
        <div style={{ display: "flex", alignItems: "center", gap: 8, overflow: "hidden" }}>
          <Terminal size={13} color="var(--accent-coral)" />
          <span style={{ fontWeight: 600, color: "var(--text-primary)" }}>
            Command Transparency Tape
          </span>
          {latest ? (
            <span className="mono" style={{ fontSize: 11, color: "var(--text-secondary)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>
              {latest.program} {latest.argsRedacted.join(" ")} ({latest.durationMs}ms · exit {latest.exitCode})
            </span>
          ) : (
            <span style={{ fontSize: 11, color: "var(--text-muted)" }}>
              Every executed Git/gix command appears here in real time
            </span>
          )}
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
          <span className="badge">{events.length}</span>
          {expanded ? <ChevronDown size={14} /> : <ChevronUp size={14} />}
        </div>
      </div>

      {expanded && (
        <div className="command-tape-list">
          {events.length === 0 ? (
            <div style={{ color: "var(--text-muted)", fontSize: 12 }}>No commands executed yet.</div>
          ) : (
            events.map((ev) => (
              <div
                key={ev.id}
                style={{
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "space-between",
                  gap: 10,
                  padding: "4px 6px",
                  borderRadius: 6,
                  background: "rgba(var(--bg-elevated-rgb), 0.6)",
                }}
              >
                <div style={{ minWidth: 0, flex: 1 }}>
                  <div className="mono" style={{ fontSize: 11, color: "var(--text-primary)" }}>
                    {ev.program} {ev.argsRedacted.join(" ")}
                  </div>
                  {(ev.stdoutPreview || ev.stderrPreview) && (
                    <div
                      className="mono"
                      style={{
                        fontSize: 11,
                        color: ev.exitCode === 0 ? "var(--text-muted)" : "var(--danger-text)",
                        whiteSpace: "nowrap",
                        overflow: "hidden",
                        textOverflow: "ellipsis",
                      }}
                      title={ev.stderrPreview || ev.stdoutPreview}
                    >
                      {ev.stderrPreview || ev.stdoutPreview}
                    </div>
                  )}
                </div>
                <div style={{ display: "flex", alignItems: "center", gap: 6, flexShrink: 0 }}>
                  <span className={`badge ${ev.exitCode === 0 ? "badge-emerald" : "badge-rose"}`}>
                    {ev.durationMs}ms
                  </span>
                  <button
                    className="btn"
                    style={{ padding: "3px 6px" }}
                    onClick={() => copyCli(ev)}
                    title="Copy CLI command"
                    aria-label="Copy CLI command"
                  >
                    <Copy size={12} />
                  </button>
                </div>
              </div>
            ))
          )}
        </div>
      )}
    </div>
  );
}
