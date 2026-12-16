import type { GraphLayout } from "../../bridge/types";

const LANE_PALETTE = [
  "#FB923C", // Solar Coral
  "#A855F7", // Cosmic Violet
  "#38BDF8", // Sky Cyan
  "#34D399", // Emerald Teal
  "#FBBF24", // Amber Gold
  "#F472B6", // Rose Pink
];

const ROW_HEIGHT = 36;
const LANE_WIDTH = 18;
const LEFT_PAD = 14;

export function ConstellationGraph({
  layout,
  selectedOid,
  onSelect,
}: {
  layout: GraphLayout;
  selectedOid: string | null;
  onSelect: (oid: string) => void;
}) {
  const railWidth = Math.max(46, LEFT_PAD * 2 + layout.maxLanes * LANE_WIDTH);
  const totalHeight = Math.max(ROW_HEIGHT, layout.rows.length * ROW_HEIGHT);

  const laneX = (lane: number) => LEFT_PAD + lane * LANE_WIDTH;
  const rowY = (rowIdx: number) => rowIdx * ROW_HEIGHT + ROW_HEIGHT / 2;

  return (
    <div style={{ position: "relative", minHeight: totalHeight }}>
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
        {layout.rows.map((row, rowIdx) =>
          row.edges.map((edge, edgeIdx) => {
            const x1 = laneX(edge.fromLane);
            const y1 = rowY(rowIdx);
            const x2 = laneX(edge.toLane);
            const y2 = rowY(edge.toRow);
            const color = LANE_PALETTE[edge.colorIndex % LANE_PALETTE.length];
            const midY = (y1 + y2) / 2;
            const d =
              x1 === x2
                ? `M ${x1} ${y1} L ${x2} ${y2}`
                : `M ${x1} ${y1} C ${x1} ${midY}, ${x2} ${midY}, ${x2} ${y2}`;

            return (
              <path
                key={`${row.commit.oid}-${edgeIdx}`}
                d={d}
                fill="none"
                stroke={color}
                strokeWidth={edge.isMerge ? 2.2 : 2}
                strokeOpacity={edge.isMerge ? 0.9 : 0.72}
                strokeDasharray={edge.isMerge ? "4 2" : undefined}
              />
            );
          })
        )}

        {layout.rows.map((row, rowIdx) => {
          const cx = laneX(row.lane);
          const cy = rowY(rowIdx);
          const color = LANE_PALETTE[row.colorIndex % LANE_PALETTE.length];
          const isSelected = row.commit.oid === selectedOid;
          return (
            <g key={`node-${row.commit.oid}`}>
              {isSelected && (
                <circle
                  cx={cx}
                  cy={cy}
                  r={8}
                  fill="none"
                  stroke="#FB923C"
                  strokeWidth={2}
                  strokeOpacity={0.75}
                />
              )}
              <circle
                cx={cx}
                cy={cy}
                r={4.5}
                fill={row.commit.parents.length > 1 ? "#090D16" : color}
                stroke={color}
                strokeWidth={2.2}
              />
            </g>
          );
        })}
      </svg>

      {layout.rows.map((row) => {
        const isSelected = row.commit.oid === selectedOid;
        return (
          <div
            key={row.commit.oid}
            className={`graph-row ${isSelected ? "selected" : ""}`}
            style={{ paddingLeft: railWidth + 4 }}
            onClick={() => onSelect(row.commit.oid)}
          >
            <span className="commit-summary">{row.commit.summary || "(no message)"}</span>
            <div style={{ display: "flex", alignItems: "center", gap: 6, flexShrink: 0 }}>
              {row.commit.refs.slice(0, 3).map((refName) => (
                <span
                  key={refName}
                  className={`badge ${
                    refName === "HEAD"
                      ? "badge-coral"
                      : refName.startsWith("tag:")
                      ? "badge-violet"
                      : ""
                  }`}
                >
                  {refName}
                </span>
              ))}
              <span className="mono" style={{ color: "var(--text-muted)", fontSize: 11 }}>
                {row.commit.shortOid}
              </span>
              <span style={{ color: "var(--text-secondary)", fontSize: 11, minWidth: 96, textAlign: "right" }}>
                {row.commit.authorName}
              </span>
            </div>
          </div>
        );
      })}
    </div>
  );
}
