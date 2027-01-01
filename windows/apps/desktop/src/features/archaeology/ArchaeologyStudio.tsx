import { useEffect, useRef, useState } from "react";
import { Bug, FileSearch, Flame, HardDrive, History, ShieldAlert } from "lucide-react";
import type {
  BisectState,
  BlameLine,
  BloatObject,
  FileHistoryEntry,
  IgnoreRuleMatch,
  PickaxeHit,
} from "../../bridge/types";
import {
  analyzeRepoBloat,
  bisectMark,
  bisectReset,
  bisectStart,
  blameFile,
  debugGitignore,
  getBisectState,
  getFileHistory,
  pickaxeSearch,
  readFileAtCommit,
} from "../../bridge/gcosmosBridge";

type ArchTab = "bisect" | "timeline" | "search" | "bloat";

function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function ArchaeologyStudio({
  repoPath,
  loading,
  onAfterMutation,
  onError,
}: {
  repoPath: string;
  loading: boolean;
  onAfterMutation: (msg: string) => Promise<void>;
  onError: (msg: string) => void;
}) {
  const [subTab, setSubTab] = useState<ArchTab>("bisect");

  const [busy, setBusy] = useState<string | null>(null);

  // Bisect
  const [bisect, setBisect] = useState<BisectState | null>(null);
  const [badRef, setBadRef] = useState("HEAD");
  const [goodRef, setGoodRef] = useState("HEAD~10");

  // File Time-Slider & Blame
  const [filePath, setFilePath] = useState("README.md");
  const [history, setHistory] = useState<FileHistoryEntry[]>([]);
  const [sliderIdx, setSliderIdx] = useState(0);
  const [fileSource, setFileSource] = useState("");
  const [blameLines, setBlameLines] = useState<BlameLine[]>([]);
  const [showBlame, setShowBlame] = useState(false);

  // Pickaxe & .gitignore
  const [pickaxeQuery, setPickaxeQuery] = useState("");
  const [isRegex, setIsRegex] = useState(false);
  const [pickaxeHits, setPickaxeHits] = useState<PickaxeHit[] | null>(null);
  const [ignorePath, setIgnorePath] = useState("node_modules/test.js");
  const [ignoreMatch, setIgnoreMatch] = useState<IgnoreRuleMatch | null>(null);

  // Bloat Radar
  const [bloatObjects, setBloatObjects] = useState<BloatObject[] | null>(null);

  const repoRef = useRef(repoPath);
  repoRef.current = repoPath;
  const scrubRef = useRef(0);
  const [loadedPath, setLoadedPath] = useState<string | null>(null);

  useEffect(() => {
    // Results of the previous repository would be misleading here.
    scrubRef.current += 1;
    setBisect(null);
    setHistory([]);
    setBlameLines([]);
    setFileSource("");
    setLoadedPath(null);
    setPickaxeHits(null);
    setIgnoreMatch(null);
    setBloatObjects(null);
    getBisectState(repoPath)
      .then((s) => repoRef.current === repoPath && setBisect(s))
      .catch(() => {});
    if (subTab === "bloat") loadBloat();
  }, [repoPath]);

  /** Runs one request, shows it as busy and drops the answer when the repository has changed. */
  const track = async <T,>(name: string, work: Promise<T>, apply: (value: T) => void) => {
    setBusy(name);
    try {
      const value = await work;
      if (repoRef.current === repoPath) apply(value);
    } catch (e) {
      if (repoRef.current === repoPath) onError(String(e));
    } finally {
      setBusy((cur) => (cur === name ? null : cur));
    }
  };

  const loadBloat = () => void track("bloat", analyzeRepoBloat(repoPath, 20), setBloatObjects);

  const runBisect = (action: Promise<{ summary: string }>) =>
    track(
      "bisect",
      action.then(async (r) => {
        await onAfterMutation(r.summary);
        return getBisectState(repoPath);
      }),
      setBisect
    );

  const runPickaxe = () => {
    const query = pickaxeQuery.trim();
    if (query) void track("pickaxe", pickaxeSearch(repoPath, query, isRegex), setPickaxeHits);
  };

  const checkIgnore = () => {
    const path = ignorePath.trim();
    if (path) void track("ignore", debugGitignore(repoPath, path), setIgnoreMatch);
  };

  const loadTimeline = async () => {
    const path = filePath.trim();
    if (!path) return;
    const request = ++scrubRef.current;
    await track(
      "timeline",
      (async () => {
        const [hist, blame] = await Promise.all([
          getFileHistory(repoPath, path, 60),
          blameFile(repoPath, path).catch(() => []),
        ]);
        const src = hist[0] ? await readFileAtCommit(repoPath, hist[0].oid, path) : "";
        return { hist, blame, src };
      })(),
      ({ hist, blame, src }) => {
        if (request !== scrubRef.current) return;
        setHistory(hist);
        setBlameLines(blame);
        setSliderIdx(0);
        setFileSource(src);
        setLoadedPath(path);
      }
    );
  };

  const scrubHistory = async (idx: number) => {
    setSliderIdx(idx);
    const entry = history[idx];
    if (!entry || !loadedPath) return;
    // Dragging the slider starts many reads; only the newest one may show its result.
    const request = ++scrubRef.current;
    try {
      const src = await readFileAtCommit(repoPath, entry.oid, loadedPath);
      if (request === scrubRef.current) setFileSource(src);
    } catch (e) {
      if (request === scrubRef.current) onError(String(e));
    }
  };

  const maxBloat = bloatObjects?.[0]?.sizeBytes || 1;

  return (
    <div style={{ flex: 1, display: "flex", flexDirection: "column", minHeight: 0, padding: 12, gap: 10 }}>
      <div className="mode-tabs" style={{ alignSelf: "flex-start" }}>
        <button className={`mode-tab ${subTab === "bisect" ? "active" : ""}`} onClick={() => setSubTab("bisect")}>
          <Bug size={13} /> Bisect Detective
        </button>
        <button className={`mode-tab ${subTab === "timeline" ? "active" : ""}`} onClick={() => setSubTab("timeline")}>
          <History size={13} /> File Time-Slider & Blame
        </button>
        <button className={`mode-tab ${subTab === "search" ? "active" : ""}`} onClick={() => setSubTab("search")}>
          <FileSearch size={13} /> Pickaxe & .gitignore Debugger
        </button>
        <button
          className={`mode-tab ${subTab === "bloat" ? "active" : ""}`}
          onClick={() => {
            setSubTab("bloat");
            if (!bloatObjects) loadBloat();
          }}
        >
          <HardDrive size={13} /> Repo Bloat Radar
        </button>
      </div>

      {subTab === "bisect" && (
        <div className="card" style={{ display: "flex", flexDirection: "column", gap: 10, flex: 1 }}>
          <div className="section-header" style={{ marginBottom: 0 }}>
            <span>Visual Bisect Detective (Binary Search Bug Hunter)</span>
            <span className={`badge ${bisect?.active ? "badge-coral" : ""}`}>
              {bisect?.active ? `Testing ${bisect.currentOid ?? "HEAD"}` : "Idle"}
            </span>
          </div>

          {!bisect?.active ? (
            <div style={{ display: "flex", gap: 8, alignItems: "center", flexWrap: "wrap" }}>
              <input className="repo-input" style={{ width: 180 }} value={badRef} onChange={(e) => setBadRef(e.target.value)} aria-label="Known bad commit" placeholder="Known Bad ref" />
              <input className="repo-input" style={{ width: 180 }} value={goodRef} onChange={(e) => setGoodRef(e.target.value)} aria-label="Known good commit" placeholder="Known Good ref" />
              <button
                className="btn btn-primary"
                disabled={loading || busy === "bisect" || !badRef.trim() || !goodRef.trim()}
                onClick={() => void runBisect(bisectStart(repoPath, badRef.trim(), goodRef.trim()))}
              >
                Start Bisect
              </button>
            </div>
          ) : (
            <div style={{ display: "flex", gap: 8 }}>
              <button
                className="btn"
                style={{ borderColor: "var(--accent-emerald)", color: "var(--accent-emerald)" }}
                disabled={loading || busy === "bisect"}
                onClick={() => void runBisect(bisectMark(repoPath, "good"))}
              >
                Mark Good
              </button>
              <button
                className="btn"
                style={{ borderColor: "var(--accent-rose)", color: "var(--danger-text)" }}
                disabled={loading || busy === "bisect"}
                onClick={() => void runBisect(bisectMark(repoPath, "bad"))}
              >
                Mark Bad
              </button>
              <button
                className="btn"
                disabled={loading || busy === "bisect"}
                onClick={() => void runBisect(bisectMark(repoPath, "skip"))}
              >
                Skip Commit
              </button>
              <button
                className="btn btn-primary"
                disabled={loading || busy === "bisect"}
                onClick={() => void runBisect(bisectReset(repoPath))}
              >
                Reset / Exit Bisect
              </button>
            </div>
          )}

          <div style={{ flex: 1, overflowY: "auto", background: "var(--bg-obsidian)", borderRadius: 8, padding: 10 }}>
            {bisect?.logLines.length ? (
              bisect.logLines.map((l, i) => (
                <div key={i} className="mono" style={{ fontSize: 12, color: "var(--text-secondary)" }}>
                  {l}
                </div>
              ))
            ) : (
              <div className="muted-empty">Start a bisect session with a known Bad commit and an older Good commit to pinpoint regressions in O(log N) steps.</div>
            )}
          </div>
        </div>
      )}

      {subTab === "timeline" && (
        <div className="card" style={{ flex: 1, display: "flex", flexDirection: "column", gap: 10, minHeight: 0 }}>
          <div style={{ display: "flex", gap: 8, alignItems: "center" }}>
            <input className="repo-input" value={filePath} onChange={(e) => setFilePath(e.target.value)} onKeyDown={(e) => e.key === "Enter" && void loadTimeline()} aria-label="File path in the repository" placeholder="Relative path (e.g. src/main.rs)" />
            <button className="btn btn-primary" disabled={busy === "timeline" || !filePath.trim()} onClick={() => void loadTimeline()}>
              {busy === "timeline" ? "Loading..." : "Load Timeline"}
            </button>
            <button className={`btn ${showBlame ? "btn-active" : ""}`} onClick={() => setShowBlame((v) => !v)}>
              <Flame size={13} /> {showBlame ? "Time-Slider" : "Blame Heatmap"}
            </button>
          </div>

          {!showBlame && history.length > 0 && (
            <div style={{ display: "flex", flexDirection: "column", gap: 6 }}>
              <input
                type="range"
                aria-label="Version of the file, newest first"
                min={0}
                max={history.length - 1}
                value={sliderIdx}
                onChange={(e) => void scrubHistory(Number(e.target.value))}
              />
              {history[sliderIdx] && (
                <div style={{ display: "flex", gap: 8, alignItems: "center", fontSize: 12 }}>
                  <span className="badge badge-coral mono">{history[sliderIdx].shortOid}</span>
                  <strong>{history[sliderIdx].summary}</strong>
                  <span style={{ color: "var(--text-muted)" }}>
                    {history[sliderIdx].author} · {new Date(history[sliderIdx].timestampEpoch * 1000).toLocaleString()}
                  </span>
                </div>
              )}
            </div>
          )}

          <div style={{ flex: 1, overflow: "auto", background: "var(--bg-obsidian)", borderRadius: 8, padding: 10 }}>
            {showBlame ? (
              blameLines.length === 0 ? (
                <div className="muted-empty">
                  {loadedPath ? "No blame information for this file." : "Enter a file path and click Load Timeline."}
                </div>
              ) : blameLines.map((b) => (
                <div key={b.lineNo} style={{ display: "grid", gridTemplateColumns: "38px 70px 110px 1fr", gap: 8, fontSize: 12, lineHeight: 1.5 }} className="mono">
                  <span style={{ color: "var(--text-muted)", textAlign: "right" }}>{b.lineNo}</span>
                  <span style={{ color: "var(--accent-coral)" }}>{b.shortOid}</span>
                  <span style={{ color: "var(--accent-violet)", overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{b.author}</span>
                  <span style={{ whiteSpace: "pre" }}>{b.content}</span>
                </div>
              ))
            ) : (
              <pre className="mono" style={{ margin: 0, fontSize: 12, whiteSpace: "pre" }}>
                {fileSource ||
                  (loadedPath === null
                    ? "Enter a file path and click Load Timeline."
                    : history.length === 0
                      ? `No commits found that touch ${loadedPath}.`
                      : "The file is empty in this version.")}
              </pre>
            )}
          </div>
        </div>
      )}

      {subTab === "search" && (
        <div className="orbit-grid" style={{ gridTemplateColumns: "1fr 1fr" }}>
          <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
            <div className="section-header" style={{ marginBottom: 0 }}>
              <span>Pickaxe History Search (-S / -G)</span>
            </div>
            <div style={{ display: "flex", gap: 6 }}>
              <input
                className="repo-input"
                placeholder="Symbol or string added/removed..."
                value={pickaxeQuery}
                onChange={(e) => setPickaxeQuery(e.target.value)}
                onKeyDown={(e) => e.key === "Enter" && runPickaxe()}
                aria-label="Text to search in history"
              />
              <label style={{ display: "flex", alignItems: "center", gap: 4, fontSize: 11 }}>
                <input type="checkbox" checked={isRegex} onChange={(e) => setIsRegex(e.target.checked)} /> Regex
              </label>
              <button
                className="btn btn-primary"
                disabled={!pickaxeQuery.trim() || busy === "pickaxe"}
                onClick={runPickaxe}
              >
                {busy === "pickaxe" ? "Searching..." : "Search"}
              </button>
            </div>
            <div style={{ flex: 1, overflowY: "auto", display: "flex", flexDirection: "column", gap: 4 }}>
              {pickaxeHits === null ? (
                <div className="muted-empty">Finds the commits that added or removed this text.</div>
              ) : pickaxeHits.length === 0 ? (
                <div className="muted-empty">No commit added or removed this text.</div>
              ) : null}
              {pickaxeHits?.map((h) => (
                <div key={h.oid} className="list-item" style={{ background: "var(--bg-obsidian)" }}>
                  <span style={{ overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{h.summary}</span>
                  <span className="badge badge-coral mono">{h.shortOid}</span>
                </div>
              ))}
            </div>
          </div>

          <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
            <div className="section-header" style={{ marginBottom: 0 }}>
              <span>.gitignore Rule Debugger (`git check-ignore -v`)</span>
            </div>
            <div style={{ display: "flex", gap: 6 }}>
              <input
                className="repo-input"
                value={ignorePath}
                onChange={(e) => setIgnorePath(e.target.value)}
                onKeyDown={(e) => e.key === "Enter" && checkIgnore()}
                aria-label="Path to test against .gitignore"
                placeholder="Path to test..."
              />
              <button
                className="btn btn-primary"
                disabled={!ignorePath.trim() || busy === "ignore"}
                onClick={checkIgnore}
              >
                Check
              </button>
            </div>
            {ignoreMatch && (
              <div className="card" style={{ background: "var(--bg-obsidian)" }}>
                {ignoreMatch.ignored ? (
                  <div style={{ color: "var(--accent-amber)" }}>
                    <ShieldAlert size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />
                    Ignored by <strong className="mono">{ignoreMatch.sourceFile}:{ignoreMatch.lineNo}</strong> → pattern{" "}
                    <span className="badge badge-coral mono">{ignoreMatch.pattern}</span>
                  </div>
                ) : (
                  <div style={{ color: "var(--accent-emerald)" }}>
                    Not ignored — eligible for tracking.
                  </div>
                )}
              </div>
            )}
          </div>
        </div>
      )}

      {subTab === "bloat" && (
        <div className="card" style={{ flex: 1, display: "flex", flexDirection: "column", gap: 8, overflowY: "auto" }}>
          <div className="section-header" style={{ marginBottom: 0 }}>
            <span>Repo Bloat Radar (Largest Historical Objects)</span>
          </div>
          {bloatObjects === null ? (
            <div className="muted-empty">
              {busy === "bloat" ? "Measuring every object in the history..." : "No results yet."}
            </div>
          ) : bloatObjects.length === 0 ? (
            <div className="muted-empty">This repository has no stored objects yet.</div>
          ) : null}
          {bloatObjects?.map((obj) => (
            <div key={obj.oid} style={{ display: "flex", flexDirection: "column", gap: 4 }}>
              <div style={{ display: "flex", justifyContent: "space-between", fontSize: 12 }}>
                <span className="mono">{obj.path}</span>
                <span className="badge badge-coral mono">{formatBytes(obj.sizeBytes)}</span>
              </div>
              <div style={{ height: 6, background: "var(--bg-obsidian)", borderRadius: 999, overflow: "hidden" }}>
                <div
                  style={{
                    height: "100%",
                    width: `${Math.max(4, Math.round((obj.sizeBytes / maxBloat) * 100))}%`,
                    background: "linear-gradient(90deg, var(--accent-coral), var(--accent-violet))",
                  }}
                />
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
