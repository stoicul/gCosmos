import { useEffect, useMemo, useRef, useState } from "react";
import { Command } from "lucide-react";
import { Modal } from "../../components/Modal";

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
  const activeRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    inputRef.current?.focus();
  }, []);

  const filtered = useMemo(() => {
    // Every typed word has to match, in any order: "main checkout" finds "Checkout branch: main".
    const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
    return actions.filter((a) => {
      const text = `${a.category} ${a.label}`.toLowerCase();
      return words.every((w) => text.includes(w));
    });
  }, [actions, query]);

  useEffect(() => {
    setCursor(0);
  }, [query]);

  useEffect(() => {
    activeRef.current?.scrollIntoView({ block: "nearest" });
  }, [cursor]);

  const execute = (action?: PaletteAction) => {
    if (!action) return;
    onClose();
    action.run();
  };

  return (
    <Modal
      label="Command Palette"
      onClose={onClose}
      style={{ width: "min(560px, 92vw)", maxHeight: "65vh" }}
    >
      <div style={{ display: "flex", alignItems: "center", gap: 10, padding: "12px 14px", borderBottom: "1px solid var(--border-subtle)" }}>
        <Command size={16} color="var(--accent-coral)" />
        <input
          ref={inputRef}
          className="palette-input"
          placeholder="Type a command or branch name..."
          role="combobox"
          aria-expanded="true"
          aria-controls="palette-list"
          aria-activedescendant={filtered[cursor] ? `palette-${filtered[cursor].id}` : undefined}
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onKeyDown={(e) => {
            const last = Math.max(0, filtered.length - 1);
            if (e.key === "ArrowDown") {
              e.preventDefault();
              setCursor((c) => (c >= last ? 0 : c + 1));
            } else if (e.key === "ArrowUp") {
              e.preventDefault();
              setCursor((c) => (c <= 0 ? last : c - 1));
            } else if (e.key === "Enter") {
              e.preventDefault();
              execute(filtered[cursor]);
            }
          }}
        />
        <span className="badge">Esc</span>
      </div>

      <div className="modal-body" id="palette-list" role="listbox" aria-label="Commands" style={{ padding: 8, gap: 4 }}>
        {filtered.length === 0 ? (
          <div style={{ padding: 14, color: "var(--text-muted)" }}>No matching commands.</div>
        ) : (
          filtered.map((action, idx) => (
            <div
              key={action.id}
              id={`palette-${action.id}`}
              ref={idx === cursor ? activeRef : undefined}
              role="option"
              aria-selected={idx === cursor}
              className={`list-item ${idx === cursor ? "active" : ""}`}
              onClick={() => execute(action)}
              onMouseMove={() => idx !== cursor && setCursor(idx)}
            >
              <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                <span className="badge">{action.category}</span>
                <span>{action.label}</span>
              </div>
              {action.shortcut && <span className="badge mono">{action.shortcut}</span>}
            </div>
          ))
        )}
      </div>
    </Modal>
  );
}
