import { useEffect, useMemo, useRef, useState } from "react";
import { Command } from "lucide-react";

export interface PaletteAction {
  id: string;
  label: string;
  category: string;
  shortcut?: string;
  run: () => void;
}

export function CommandPalette({
  actions,
  onClose,
}: {
  actions: PaletteAction[];
  onClose: () => void;
}) {
  const [query, setQuery] = useState("");
  const [cursor, setCursor] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    inputRef.current?.focus();
  }, []);

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return actions;
    return actions.filter(
      (a) =>
        a.label.toLowerCase().includes(q) || a.category.toLowerCase().includes(q)
    );
  }, [actions, query]);

  useEffect(() => {
    setCursor(0);
  }, [query]);

  const execute = (action?: PaletteAction) => {
    if (!action) return;
    onClose();
    action.run();
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div
        className="modal-card"
        style={{ width: "min(560px, 92vw)", maxHeight: "65vh" }}
        onClick={(e) => e.stopPropagation()}
      >
        <div style={{ display: "flex", alignItems: "center", gap: 10, padding: "12px 14px", borderBottom: "1px solid var(--border-subtle)" }}>
          <Command size={16} color="#FB923C" />
          <input
            ref={inputRef}
            className="palette-input"
            placeholder="Type a Git or Observatory command..."
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Escape") {
                onClose();
              } else if (e.key === "ArrowDown") {
                e.preventDefault();
                setCursor((c) => Math.min(c + 1, Math.max(0, filtered.length - 1)));
              } else if (e.key === "ArrowUp") {
                e.preventDefault();
                setCursor((c) => Math.max(0, c - 1));
              } else if (e.key === "Enter") {
                e.preventDefault();
                execute(filtered[cursor]);
              }
            }}
          />
          <span className="badge">Esc</span>
        </div>

        <div className="modal-body" style={{ padding: 8, gap: 4 }}>
          {filtered.length === 0 ? (
            <div style={{ padding: 14, color: "var(--text-muted)" }}>
              No matching commands.
            </div>
          ) : (
            filtered.slice(0, 30).map((action, idx) => (
              <div
                key={action.id}
                className={`list-item ${idx === cursor ? "active" : ""}`}
                onClick={() => execute(action)}
                onMouseEnter={() => setCursor(idx)}
              >
                <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                  <span className="badge">{action.category}</span>
                  <span>{action.label}</span>
                </div>
                {action.shortcut && (
                  <span className="badge mono">{action.shortcut}</span>
                )}
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
