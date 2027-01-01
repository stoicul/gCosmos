import { useState } from "react";
import type { ImageDiffData } from "../../bridge/types";

export function ImageDiffViewer({ image }: { image: ImageDiffData }) {
  const [mode, setMode] = useState<"side" | "wipe" | "onion">("side");
  const [slider, setSlider] = useState(50);

  return (
    <div className="diff-viewer">
      <div className="diff-toolbar">
        <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
          <span className="mono" style={{ fontWeight: 700 }}>{image.path}</span>
          <span className="badge badge-violet">{image.mimeType}</span>
        </div>
        <div style={{ display: "flex", gap: 4 }}>
          {(["side", "wipe", "onion"] as const).map((m) => (
            <button
              key={m}
              className={`btn ${mode === m ? "btn-active" : ""}`}
              style={{ padding: "3px 8px", fontSize: 11, textTransform: "capitalize" }}
              aria-pressed={mode === m}
              onClick={() => setMode(m)}
            >
              {m === "side" ? "Side-by-Side" : m === "wipe" ? "Wipe Slider" : "Onion-Skin"}
            </button>
          ))}
        </div>
      </div>

      <div className="diff-scroll" style={{ padding: 16 }}>
        {mode === "side" ? (
          <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 16 }}>
            <div className="card" style={{ textAlign: "center" }}>
              <div className="section-header"><span>Before (HEAD)</span></div>
              {image.oldDataUrl ? (
                <img src={image.oldDataUrl} alt="Before" style={{ maxWidth: "100%", maxHeight: 380 }} />
              ) : (
                <div className="muted-empty">New image</div>
              )}
            </div>
            <div className="card" style={{ textAlign: "center" }}>
              <div className="section-header"><span>After (Current)</span></div>
              {image.newDataUrl ? (
                <img src={image.newDataUrl} alt="After" style={{ maxWidth: "100%", maxHeight: 380 }} />
              ) : (
                <div className="muted-empty">Deleted image</div>
              )}
            </div>
          </div>
        ) : (
          <div style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 12 }}>
            <label className="image-slider">
              <span>Before</span>
            <input
              type="range"
              min={0}
              max={100}
              value={slider}
              onChange={(e) => setSlider(Number(e.target.value))}
              aria-label={mode === "wipe" ? "Share of the new image shown" : "Opacity of the new image"}
              style={{ width: 320, maxWidth: "50vw" }}
            />
              <span>After</span>
            </label>
            <div style={{ position: "relative", display: "inline-block", border: "1px solid var(--border-subtle)", borderRadius: 8, overflow: "hidden" }}>
              {image.oldDataUrl && (
                <img src={image.oldDataUrl} alt="Old" style={{ display: "block", maxHeight: 400 }} />
              )}
              {image.newDataUrl && (
                <img
                  src={image.newDataUrl}
                  alt="New"
                  style={{
                    position: image.oldDataUrl ? "absolute" : "relative",
                    top: 0,
                    left: 0,
                    maxHeight: 400,
                    opacity: mode === "onion" ? slider / 100 : 1,
                    clipPath: mode === "wipe" ? `inset(0 ${100 - slider}% 0 0)` : undefined,
                  }}
                />
              )}
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
