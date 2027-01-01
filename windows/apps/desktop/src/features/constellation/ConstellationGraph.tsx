import { useMemo, useRef } from "react";
import { ChevronRight, Cloud, GitBranch, Layers, Star, Tag } from "lucide-react";
import { clickable } from "../../components/a11y";
import type {
  GraphLayout,
  GraphRow,
  MacroCapsule,
  ZoomOrbit,
} from "../../bridge/types";

const LANE_PALETTE = [
  "#FB923C", // Solar Coral
  "#A855F7", // Cosmic Violet
  "#38BDF8", // Sky Cyan
  "#34D399", // Emerald Teal
  "#FBBF24", // Amber Gold
  "#F472B6", // Rose Pink
];

const LANE_WIDTH = 18;
const LEFT_PAD = 14;

type VisibleItem =
  | { kind: "row"; row: GraphRow; origIdx: number }
  | { kind: "capsule"; capsule: MacroCapsule };

function rowRefOrSha(row: GraphRow): string {
  return (
    row.commit.refs.find((r) => r !== "HEAD" && !r.startsWith("tag:")) ??
    row.commit.oid
  );
}

function classifyRef(refName: string): "head" | "tag" | "remote" | "local" {
  if (refName === "HEAD") return "head";
  if (refName.startsWith("tag:")) return "tag";
  if (refName.startsWith("origin/") || refName.startsWith("upstream/")) {
    return "remote";
  }
  return "local";
}

function formatRefLabel(refName: string): string {
  return refName.startsWith("tag: ") ? refName.slice(5) : refName;
}

function relativeAge(epochSec: number): string {
  const diff = Math.max(0, Math.floor(Date.now() / 1000) - epochSec);
  if (diff < 60) return `${diff}s`;
  if (diff < 3600) return `${Math.floor(diff / 60)}m`;
  if (diff < 86400) return `${Math.floor(diff / 3600)}h`;
  if (diff < 2592000) return `${Math.floor(diff / 86400)}d`;
  if (diff < 31536000) return `${Math.floor(diff / 2592000)}mo`;
  return `${Math.floor(diff / 31536000)}y`;
}

export function ConstellationGraph({
  layout,
  filteredRows,
  macroCapsules,
  zoomOrbit,
  expandedCapsuleIds,
  isFiltered,
  selectedOid,
  ghostTargetOid,
  worktreeOids,
  onSelect,
  onToggleCapsule,
  onDragSourceStart,
  onGhostHover,
  onGhostEnd,
  onGhostDrop,
}: {
  layout: GraphLayout;
  filteredRows: GraphRow[];
  macroCapsules: MacroCapsule[];
  zoomOrbit: ZoomOrbit;
  expandedCapsuleIds: string[];
  isFiltered: boolean;
  selectedOid: string | null;
  ghostTargetOid: string | null;
  worktreeOids?: Record<string, string>;
  onSelect: (oid: string) => void;
  onToggleCapsule: (capsuleId: string) => void;
  onDragSourceStart: (sourceRef: string, sourceOid: string) => void;
  onGhostHover: (targetOid: string, targetRef: string) => void;
  onGhostEnd: () => void;
  onGhostDrop: (targetOid: string, targetRef: string) => void;
}) {
  const rowHeight = zoomOrbit === "micro" ? 54 : 36;

  const { items, origToVisIdx } = useMemo(() => {
    if (isFiltered || zoomOrbit !== "macro" || macroCapsules.length === 0) {
      const map = new Map<number, number>();
      const list: VisibleItem[] = filteredRows.map((row, idx) => {
        map.set(idx, idx);
        return { kind: "row", row, origIdx: idx };
      });
      return { items: list, origToVisIdx: map };
    }

    const capsuleByStart = new Map<number, MacroCapsule>();
    for (const c of macroCapsules) {
      if (!expandedCapsuleIds.includes(c.id)) {
        capsuleByStart.set(c.startRow, c);
      }
    }

    const list: VisibleItem[] = [];
    const map = new Map<number, number>();
    let idx = 0;
    while (idx < filteredRows.length) {
      const cap = capsuleByStart.get(idx);
      if (cap) {
        const visIdx = list.length;
        list.push({ kind: "capsule", capsule: cap });
        for (let r = cap.startRow; r <= cap.endRow; r++) {
          map.set(r, visIdx);
        }
        idx = cap.endRow + 1;
      } else {
        const visIdx = list.length;
        list.push({ kind: "row", row: filteredRows[idx], origIdx: idx });
        map.set(idx, visIdx);
        idx += 1;
      }
    }
    return { items: list, origToVisIdx: map };
  }, [expandedCapsuleIds, filteredRows, isFiltered, macroCapsules, zoomOrbit]);

  const listRef = useRef<HTMLDivElement>(null);
  const rowOids = items.flatMap((it) => (it.kind === "row" ? [it.row.commit.oid] : []));
  // Tab reaches the list once, the arrow keys move inside it.
  const tabStopOid = selectedOid && rowOids.includes(selectedOid) ? selectedOid : rowOids[0];

  const railWidth = isFiltered
    ? 28
    : Math.max(46, LEFT_PAD * 2 + layout.maxLanes * LANE_WIDTH);
  const totalHeight = Math.max(rowHeight, items.length * rowHeight);

  const laneX = (lane: number) => LEFT_PAD + lane * LANE_WIDTH;
  const rowY = (visIdx: number) => visIdx * rowHeight + rowHeight / 2;

  return (
    <div style={{ display: "flex", flexDirection: "column", minWidth: "100%" }}>
      {/* GitLens-style Column Header */}
      <div className="constellation-header-row">
        <span>GRAPH &amp; MESSAGE</span>
        <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
          <span className="graph-col-author" style={{ width: 96, textAlign: "right" }}>AUTHOR</span>
          <span style={{ width: 38, textAlign: "right" }}>AGE</span>
          <span className="graph-col-sha" style={{ width: 56, textAlign: "right" }}>SHA</span>
        </div>
      </div>

      <div
        ref={listRef}
        role="listbox"
        aria-label="Commits"
        style={{ position: "relative", minHeight: totalHeight }}
        onKeyDown={(e) => {
          if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
          const from = rowOids.indexOf((e.target as HTMLElement).dataset.oid ?? "");
          const next = from < 0 ? undefined : rowOids[from + (e.key === "ArrowDown" ? 1 : -1)];
          e.preventDefault();
          if (!next) return;
          onSelect(next);
          listRef.current?.querySelector<HTMLElement>(`[data-oid="${next}"]`)?.focus();
        }}
      >
        <svg
          width={railWidth}
          height={totalHeight}
          style={{
            position: "absolute",
            top: 0,
            left: 0,
            pointerEvents: "none",
          }}
        >
          {!isFiltered &&
            items.map((item, visIdx) => {
              if (item.kind === "capsule") {
                const firstRow = layout.rows[item.capsule.startRow];
                if (!firstRow) return null;
                const lastRow = layout.rows[item.capsule.endRow] ?? firstRow;
                const x1 = laneX(firstRow.lane);
                const y1 = rowY(visIdx);
                return lastRow.edges.map((edge, edgeIdx) => {
                  const toVis = origToVisIdx.get(edge.toRow);
                  if (toVis === undefined) return null;
                  const x2 = laneX(edge.toLane);
                  const y2 = rowY(toVis);
                  const color = LANE_PALETTE[edge.colorIndex % LANE_PALETTE.length];
                  const midY = (y1 + y2) / 2;
                  const d =
                    x1 === x2
                      ? `M ${x1} ${y1} L ${x2} ${y2}`
                      : `M ${x1} ${y1} C ${x1} ${midY}, ${x2} ${midY}, ${x2} ${y2}`;
                  return (
                    <path
                      key={`cap-${item.capsule.id}-${edgeIdx}`}
                      d={d}
                      fill="none"
                      stroke={color}
                      strokeWidth={2}
                      strokeOpacity={0.7}
                    />
                  );
                });
              }

              return item.row.edges.map((edge, edgeIdx) => {
                const toVis = origToVisIdx.get(edge.toRow);
                if (toVis === undefined) return null;
                const x1 = laneX(edge.fromLane);
                const y1 = rowY(visIdx);
                const x2 = laneX(edge.toLane);
                const y2 = rowY(toVis);
                const color = LANE_PALETTE[edge.colorIndex % LANE_PALETTE.length];
                const midY = (y1 + y2) / 2;
                const d =
                  x1 === x2
                    ? `M ${x1} ${y1} L ${x2} ${y2}`
                    : `M ${x1} ${y1} C ${x1} ${midY}, ${x2} ${midY}, ${x2} ${y2}`;

                return (
                  <path
                    key={`${item.row.commit.oid}-${edgeIdx}`}
                    d={d}
                    fill="none"
                    stroke={color}
                    strokeWidth={edge.isMerge ? 2.2 : 2}
                    strokeOpacity={edge.isMerge ? 0.9 : 0.72}
                    strokeDasharray={edge.isMerge ? "4 2" : undefined}
                  />
                );
              });
            })}

          {items.map((item, visIdx) => {
            if (item.kind === "capsule") {
              const firstRow = layout.rows[item.capsule.startRow];
              const lane = firstRow?.lane ?? 0;
              const color =
                LANE_PALETTE[(firstRow?.colorIndex ?? 0) % LANE_PALETTE.length];
              const cx = laneX(lane);
              const cy = rowY(visIdx);
              return (
                <rect
                  key={`cap-node-${item.capsule.id}`}
                  x={cx - 6}
                  y={cy - 6}
                  width={12}
                  height={12}
                  rx={4}
                  fill="var(--bg-elevated)"
                  stroke={color}
                  strokeWidth={2}
                />
              );
            }

            const row = item.row;
            const cx = isFiltered ? 14 : laneX(row.lane);
            const cy = rowY(visIdx);
            const color = LANE_PALETTE[row.colorIndex % LANE_PALETTE.length];
            const isSelected = row.commit.oid === selectedOid;
            const isGhostTarget = row.commit.oid === ghostTargetOid;
            const isHead = row.commit.refs.includes("HEAD");
            return (
              <g key={`node-${row.commit.oid}`}>
                {isHead && (
                  <circle
                    cx={cx}
                    cy={cy}
                    r={10}
                    fill="var(--accent-coral)"
                    fillOpacity={0.22}
                  />
                )}
                {(isSelected || isGhostTarget) && (
                  <circle
                    cx={cx}
                    cy={cy}
                    r={8.5}
                    fill="none"
                    stroke={isGhostTarget ? "#A855F7" : "var(--accent-coral)"}
                    strokeWidth={2}
                    strokeOpacity={0.85}
                  />
                )}
                <circle
                  cx={cx}
                  cy={cy}
                  r={4.5}
                  fill={row.commit.parents.length > 1 ? "var(--bg-obsidian)" : color}
                  stroke={color}
                  strokeWidth={2.2}
                />
              </g>
            );
          })}
        </svg>

        {items.map((item) => {
          if (item.kind === "capsule") {
            const c = item.capsule;
            return (
              <div
                key={c.id}
                className="graph-row graph-capsule-row"
                style={{ height: rowHeight, paddingLeft: railWidth + 4 }}
                {...clickable(() => onToggleCapsule(c.id))}
                title="Click to expand collapsed commits"
              >
                <span className="badge badge-violet" style={{ marginRight: 8 }}>
                  <Layers size={11} />
                  {c.count} linear commits
                </span>
                <span className="commit-summary" style={{ color: "var(--text-secondary)" }}>
                  {c.summaryHint} · ({c.authors.join(", ")})
                </span>
                <span style={{ display: "inline-flex", alignItems: "center", gap: 4, fontSize: 11, color: "var(--accent-coral)" }}>
                  Expand <ChevronRight size={13} />
                </span>
              </div>
            );
          }

          const row = item.row;
          const isSelected = row.commit.oid === selectedOid;
          const isGhostTarget = row.commit.oid === ghostTargetOid;
          const isHead = row.commit.refs.includes("HEAD");
          const wtLabel = worktreeOids?.[row.commit.oid];
          const refLabel = rowRefOrSha(row);

          return (
            <div
              key={row.commit.oid}
              className={`graph-row ${isSelected ? "selected" : ""} ${
                isGhostTarget ? "ghost-target" : ""
              }`}
              style={{
                height: rowHeight,
                paddingLeft: railWidth + 4,
                background: !isSelected && isHead ? "color-mix(in srgb, var(--accent-coral) 6%, transparent)" : undefined,
              }}
              draggable
              onDragStart={(e) => {
                e.dataTransfer.setData("text/plain", refLabel);
                onDragSourceStart(refLabel, row.commit.oid);
              }}
              onDragOver={(e) => {
                e.preventDefault();
                onGhostHover(row.commit.oid, refLabel);
              }}
              onDragEnd={onGhostEnd}
              onDrop={(e) => {
                e.preventDefault();
                onGhostDrop(row.commit.oid, refLabel);
              }}
              {...clickable(() => onSelect(row.commit.oid))}
              role="option"
              aria-selected={isSelected}
              tabIndex={row.commit.oid === tabStopOid ? 0 : -1}
              data-oid={row.commit.oid}
            >
              <div style={{ flex: 1, minWidth: 0, display: "flex", flexDirection: "column", justifyContent: "center" }}>
                <div style={{ display: "flex", alignItems: "center", gap: 7, minWidth: 0 }}>
                  {wtLabel && (
                    <span
                      className="ref-pill badge-violet"
                      title={`Worktree: ${wtLabel}`}
                    >
                      <Layers size={9} /> WT
                    </span>
                  )}

                  {row.commit.refs.slice(0, 2).map((refName) => {
                    const kind = classifyRef(refName);
                    return (
                      <span
                        key={refName}
                        className={`ref-pill ${
                          kind === "head"
                            ? "badge-coral"
                            : kind === "tag"
                              ? "badge-amber"
                              : kind === "remote"
                                ? "ref-pill-remote"
                                : "badge-emerald"
                        }`}
                        title={refName}
                      >
                        {kind === "head" && <Star size={9} />}
                        {kind === "local" && <GitBranch size={9} />}
                        {kind === "remote" && <Cloud size={9} />}
                        {kind === "tag" && <Tag size={9} />}
                        <span>{formatRefLabel(refName)}</span>
                      </span>
                    );
                  })}

                  <span
                    className="commit-summary"
                    style={{
                      flex: 1,
                      minWidth: 0,
                      fontWeight: isSelected || isHead ? 600 : 400,
                    }}
                  >
                    {row.commit.summary || "(no message)"}
                  </span>

                  <div style={{ display: "flex", alignItems: "center", gap: 10, flexShrink: 0 }}>
                    <span
                      className="graph-col-author"
                      style={{
                        color: "var(--text-secondary)",
                        fontSize: 11,
                        width: 96,
                        textAlign: "right",
                        overflow: "hidden",
                        textOverflow: "ellipsis",
                        whiteSpace: "nowrap",
                      }}
                    >
                      {row.commit.authorName}
                    </span>
                    <span
                      className="mono"
                      style={{
                        color: "var(--text-muted)",
                        fontSize: 10.5,
                        width: 38,
                        textAlign: "right",
                      }}
                    >
                      {relativeAge(row.commit.timestampEpoch)}
                    </span>
                    <span
                      className="mono graph-col-sha"
                      style={{
                        color: "var(--text-muted)",
                        fontSize: 11,
                        width: 56,
                        textAlign: "right",
                      }}
                    >
                      {row.commit.shortOid}
                    </span>
                  </div>
                </div>

                {zoomOrbit === "micro" && (
                  <div style={{ display: "flex", gap: 10, fontSize: 11, color: "var(--text-muted)", marginTop: 2 }}>
                    <span>{row.commit.authorEmail}</span>
                    <span>{new Date(row.commit.timestampEpoch * 1000).toLocaleString()}</span>
                    <span>{row.commit.parents.length} parent(s)</span>
                  </div>
                )}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
