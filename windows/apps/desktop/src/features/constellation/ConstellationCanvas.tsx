import React, { useMemo, useRef, useState } from "react";
import {
  Archive,
  Cloud,
  GitBranch,
  GitCommitHorizontal,
  GitPullRequest,
  Home,
  Layers,
  Maximize2,
  Minus,
  Pencil,
  Plus,
  RefreshCw,
  Search,
  Sparkles,
  Terminal,
  X,
} from "lucide-react";
import { clickable } from "../../components/a11y";
import type {
  BranchRef,
  CommitDetail,
  ForgePullRequest,
  GraphLayout,
  GraphRow,
  RepoSummary,
  StackBranchNode,
  StashEntry,
  WorktreeInfo,
} from "../../bridge/types";
import { normalizeProjectKey } from "../settings/themes";

const LANE_PALETTE = [
  "#FB923C",
  "#A855F7",
  "#38BDF8",
  "#34D399",
  "#FBBF24",
  "#F472B6",
];

type NodeKind =
  | { type: "remote"; name: string; refCount: number }
  | { type: "worktree"; wt: WorktreeInfo }
  | { type: "branch"; branch: BranchRef; aheadCount: number; stackParent: string | null }
  | { type: "commit"; row: GraphRow }
  | { type: "dirtyTree"; worktreePath: string; label: string; count: number; isMain: boolean }
  | { type: "pr"; pr: ForgePullRequest }
  | { type: "stash"; stash: StashEntry };

interface CanvasNode {
  id: string;
  kind: NodeKind;
  title: string;
  subtitle: string;
  trackIndex: number;
  x: number;
  y: number;
  width: number;
  height: number;
  color: string;
  isLive: boolean;
  isHead: boolean;
  badges: string[];
  searchTokens: string;
}

type EdgeKind =
  | "commitChain"
  | "branchFork"
  | "worktreeLink"
  | "stackLink"
  | "remoteSync"
  | "dirtyLink"
  | "prSource"
  | "prTarget"
  | "stashAnchor";

interface CanvasEdge {
  id: string;
  fromId: string;
  toId: string;
  x1: number;
  y1: number;
  x2: number;
  y2: number;
  kind: EdgeKind;
  color: string;
  label?: string;
}

interface TrackLabel {
  index: number;
  title: string;
  subtitle: string;
  color: string;
  isLive: boolean;
  y: number;
}

function wtBasename(p: string): string {
  return p.replace(/\\/g, "/").split("/").filter(Boolean).pop() ?? p;
}

export const ConstellationCanvas: React.FC<{
  summary: RepoSummary | null;
  layout: GraphLayout | null;
  worktrees: WorktreeInfo[];
  prs: ForgePullRequest[];
  stacks: StackBranchNode[];
  stashes: StashEntry[];
  liveActivityByWorktree: Record<string, number>;
  commitDetail: CommitDetail | null;
  onRefresh: () => void;
  onFocusWorktree: (wtPath: string, isMain: boolean, view: "live" | "history" | "staging") => void;
  onOpenTerminal: (path: string) => void;
  onCheckoutBranch: (branchName: string) => void;
  onSpawnWorktree: (branchName: string) => void;
  onOpenPrTab: (prNumber: number) => void;
  onOpenPrWorktree: (pr: ForgePullRequest) => void;
  onSelectCommit: (oid: string) => void;
  onCherryPick: (oid: string) => void;
  onRevertCommit: (oid: string) => void;
  onOpenHistoryCommit: (oid: string) => void;
  onApplyStash: (ref: string) => void;
  onDropStash: (ref: string) => void;
  onFetchRemotes: () => void;
}> = ({
  summary,
  layout,
  worktrees,
  prs,
  stacks,
  stashes,
  liveActivityByWorktree,
  commitDetail,
  onRefresh,
  onFocusWorktree,
  onOpenTerminal,
  onCheckoutBranch,
  onSpawnWorktree,
  onOpenPrTab,
  onOpenPrWorktree,
  onSelectCommit,
  onCherryPick,
  onRevertCommit,
  onOpenHistoryCommit,
  onApplyStash,
  onDropStash,
  onFetchRemotes,
}) => {
  const [zoom, setZoom] = useState(1);
  const [pan, setPan] = useState({ x: 20, y: 20 });
  const [selectedNodeId, setSelectedNodeId] = useState<string | null>(null);
  const [hoveredNodeId, setHoveredNodeId] = useState<string | null>(null);
  const [isolateFocus, setIsolateFocus] = useState(false);
  const [inspectorOpen, setInspectorOpen] = useState(false);
  const [canvasSearch, setCanvasSearch] = useState("");
  const [showWorktrees, setShowWorktrees] = useState(true);
  const [showBranches, setShowBranches] = useState(true);
  const [showPrs, setShowPrs] = useState(true);
  const [showCommits, setShowCommits] = useState(true);
  const [showRemotesAndTags, setShowRemotesAndTags] = useState(true);

  const viewportRef = useRef<HTMLDivElement>(null);
  const panDragRef = useRef<{ startX: number; startY: number; origX: number; origY: number } | null>(null);

  const graph = useMemo(() => {
    if (!summary) {
      return {
        nodes: [] as CanvasNode[],
        edges: [] as CanvasEdge[],
        trackLabels: [] as TrackLabel[],
        width: 960,
        height: 520,
        stats: { trees: 0, branches: 0, prs: 0, commits: 0 },
      };
    }

    const nowMs = Date.now();
    const isWtLive = (wt: WorktreeInfo) => {
      const obs = liveActivityByWorktree[normalizeProjectKey(wt.path)] ?? 0;
      const disk = (wt.lastActivityEpoch ?? 0) * 1000;
      const best = Math.max(obs, disk);
      return best > 0 && nowMs - best <= 180_000;
    };

    const rows = layout?.rows ?? [];
    const rowByOid = new Map(rows.map((r) => [r.commit.oid, r]));
    const tagsByOid = new Map<string, string[]>();
    for (const t of summary.tags) {
      const list = tagsByOid.get(t.targetOid) ?? [];
      list.push(t.name);
      tagsByOid.set(t.targetOid, list);
    }
    const stackByName = new Map(stacks.map((s) => [s.name, s]));

    const effectiveWts: WorktreeInfo[] =
      worktrees.length > 0
        ? worktrees
        : [
            {
              path: summary.rootPath,
              headOid: summary.headOid ?? "",
              branch: summary.headRef,
              isMain: true,
              isDetached: summary.isDetached,
              isPrunable: false,
              dirtyCount: summary.dirtyCount,
              lastActivityEpoch: summary.lastActivityEpoch,
            },
          ];

    const mainWt = effectiveWts.find((w) => w.isMain) ?? effectiveWts[0];
    const linkedWts = effectiveWts.filter((w) => !w.isMain);
    const wtBranches = new Set(effectiveWts.map((w) => w.branch).filter(Boolean) as string[]);

    const trunkName =
      summary.localBranches.find((b) => b.name === "main" || b.name === "master")?.name ??
      mainWt.branch ??
      summary.headRef ??
      "main";
    const trunkOid =
      summary.localBranches.find((b) => b.name === trunkName)?.targetOid ?? mainWt.headOid;

    const trunkChain: GraphRow[] = [];
    const trunkOidSet = new Set<string>();
    let curOid: string | undefined = trunkOid;
    while (curOid && trunkChain.length < 10) {
      const r = rowByOid.get(curOid);
      if (!r) break;
      trunkChain.push(r);
      trunkOidSet.add(curOid);
      curOid = r.commit.parents[0];
    }
    if (trunkChain.length === 0) {
      for (const r of rows.slice(0, 8)) {
        trunkChain.push(r);
        trunkOidSet.add(r.commit.oid);
      }
    }
    const orderedTrunk = [...trunkChain].reverse();

    const nodes: CanvasNode[] = [];
    const edges: CanvasEdge[] = [];
    const trackLabels: TrackLabel[] = [];

    const rowSpacing = 118;
    const topY = 96;
    const remoteX = 120;
    const commitStartX = 310;
    const commitStepX = 92;
    const tipBaseX = commitStartX + Math.max(4, orderedTrunk.length) * commitStepX + 90;
    const dirtyOffsetX = 170;
    const prColumnX = tipBaseX + 345;

    const posMap = new Map<string, { x: number; y: number }>();
    const branchAnchor = new Map<string, string>();
    const commitAnchor = new Map<string, string>();

    const remoteNames = summary.remotes.length > 0 ? summary.remotes : ["origin"];
    if (showRemotesAndTags) {
      remoteNames.slice(0, 3).forEach((rName, rIdx) => {
        const ry = topY + rIdx * 96;
        const rId = `remote:${rName}`;
        const rCount = summary.remoteBranches.filter((b) => b.name.startsWith(`${rName}/`)).length;
        posMap.set(rId, { x: remoteX, y: ry });
        nodes.push({
          id: rId,
          kind: { type: "remote", name: rName, refCount: rCount },
          title: rName,
          subtitle: `${rCount} tracking refs`,
          trackIndex: rIdx,
          x: remoteX,
          y: ry,
          width: 150,
          height: 54,
          color: "#F59E0B",
          isLive: false,
          isHead: false,
          badges: ["REMOTE"],
          searchTokens: `remote ${rName}`.toLowerCase(),
        });
      });
    }

    // Track 0: Main Repo Tree
    const mainY = topY;
    const mainLive = isWtLive(mainWt);
    const mainLabel = mainWt.branch ?? summary.headRef ?? "main";
    trackLabels.push({
      index: 0,
      title: "MAIN TREE",
      subtitle: mainLabel,
      color: "#FB923C",
      isLive: mainLive,
      y: mainY,
    });

    let prevCommitId: string | null = null;
    if (showCommits) {
      orderedTrunk.forEach((row, cIdx) => {
        const cx = commitStartX + cIdx * commitStepX;
        const cId = `commit:${row.commit.oid}`;
        posMap.set(cId, { x: cx, y: mainY });
        commitAnchor.set(row.commit.oid, cId);
        const tags = tagsByOid.get(row.commit.oid) ?? [];
        nodes.push({
          id: cId,
          kind: { type: "commit", row },
          title: row.commit.shortOid,
          subtitle: row.commit.summary,
          trackIndex: 0,
          x: cx,
          y: mainY,
          width: 68,
          height: 52,
          color: "#FB923C",
          isLive: false,
          isHead: row.commit.refs.includes("HEAD"),
          badges: showRemotesAndTags ? tags : [],
          searchTokens: `${row.commit.shortOid} ${row.commit.summary} ${row.commit.authorName} ${tags.join(" ")}`.toLowerCase(),
        });
        if (prevCommitId) {
          const pp = posMap.get(prevCommitId)!;
          edges.push({
            id: `chain-${prevCommitId}-${cId}`,
            fromId: prevCommitId,
            toId: cId,
            x1: pp.x,
            y1: pp.y,
            x2: cx,
            y2: mainY,
            kind: "commitChain",
            color: "#FB923C",
          });
        }
        prevCommitId = cId;
      });
    }

    const mainWtId = `wt:${mainWt.path}`;
    posMap.set(mainWtId, { x: tipBaseX, y: mainY });
    branchAnchor.set(mainLabel, mainWtId);
    if (showWorktrees) {
      const badges = ["MAIN"];
      if ((mainWt.dirtyCount ?? 0) > 0) badges.push(`${mainWt.dirtyCount}M`);
      if (mainLive) badges.push("LIVE");
      nodes.push({
        id: mainWtId,
        kind: { type: "worktree", wt: mainWt },
        title: mainLabel,
        subtitle: wtBasename(mainWt.path),
        trackIndex: 0,
        x: tipBaseX,
        y: mainY,
        width: 178,
        height: 64,
        color: "#FB923C",
        isLive: mainLive,
        isHead: mainWt.branch === summary.headRef,
        badges,
        searchTokens: `main tree ${mainLabel} ${mainWt.path}`.toLowerCase(),
      });

      if (prevCommitId) {
        const pp = posMap.get(prevCommitId)!;
        edges.push({
          id: `tip-${prevCommitId}-${mainWtId}`,
          fromId: prevCommitId,
          toId: mainWtId,
          x1: pp.x,
          y1: pp.y,
          x2: tipBaseX - 89,
          y2: mainY,
          kind: "worktreeLink",
          color: "#FB923C",
        });
      }

      if (showRemotesAndTags && remoteNames[0]) {
        const rPos = posMap.get(`remote:${remoteNames[0]}`);
        const targetId = prevCommitId ?? mainWtId;
        const tPos = posMap.get(targetId);
        if (rPos && tPos) {
          edges.push({
            id: `rem-main-${remoteNames[0]}`,
            fromId: `remote:${remoteNames[0]}`,
            toId: targetId,
            x1: rPos.x + 75,
            y1: rPos.y,
            x2: tPos.x - (targetId === mainWtId ? 89 : 10),
            y2: tPos.y,
            kind: "remoteSync",
            color: "#F59E0B",
            label: "tracks",
          });
        }
      }

      if ((mainWt.dirtyCount ?? 0) > 0) {
        const dId = `dirty:${mainWt.path}`;
        const dx = tipBaseX + dirtyOffsetX;
        posMap.set(dId, { x: dx, y: mainY });
        nodes.push({
          id: dId,
          kind: {
            type: "dirtyTree",
            worktreePath: mainWt.path,
            label: mainLabel,
            count: mainWt.dirtyCount ?? 0,
            isMain: true,
          },
          title: "Working Tree",
          subtitle: `${mainWt.dirtyCount} modified file(s)`,
          trackIndex: 0,
          x: dx,
          y: mainY,
          width: 138,
          height: 52,
          color: "#FBBF24",
          isLive: mainLive,
          isHead: false,
          badges: ["UNCOMMITTED"],
          searchTokens: `dirty working tree ${mainLabel}`.toLowerCase(),
        });
        edges.push({
          id: `edge-dirty-${mainWtId}`,
          fromId: mainWtId,
          toId: dId,
          x1: tipBaseX + 89,
          y1: mainY,
          x2: dx - 69,
          y2: mainY,
          kind: "dirtyLink",
          color: "#FBBF24",
        });
      }
    }

    const traceUniqueBranch = (tipOid: string) => {
      const unique: GraphRow[] = [];
      let cur: string | undefined = tipOid;
      let forkOid: string | undefined;
      while (cur && unique.length < 6) {
        if (trunkOidSet.has(cur)) {
          forkOid = cur;
          break;
        }
        const r = rowByOid.get(cur);
        if (!r) break;
        unique.push(r);
        cur = r.commit.parents[0];
      }
      if (!forkOid && unique.length > 0) {
        const p = unique[unique.length - 1].commit.parents[0];
        if (p && trunkOidSet.has(p)) forkOid = p;
      }
      return { unique: unique.reverse(), forkOid };
    };

    let nextTrackIdx = 1;

    // Parallel Linked Worktree Trees
    if (showWorktrees) {
      linkedWts.forEach((wt, wIdx) => {
        const trackIdx = nextTrackIdx++;
        const ty = topY + trackIdx * rowSpacing;
        const color = LANE_PALETTE[(wIdx + 1) % LANE_PALETTE.length];
        const wtLabel = wt.branch ?? wtBasename(wt.path);
        const live = isWtLive(wt);
        trackLabels.push({
          index: trackIdx,
          title: "PARALLEL TREE",
          subtitle: wtLabel,
          color,
          isLive: live,
          y: ty,
        });

        const traced = traceUniqueBranch(wt.headOid);
        const forkAnchorId =
          (traced.forkOid ? commitAnchor.get(traced.forkOid) : undefined) ??
          (orderedTrunk[0] ? commitAnchor.get(orderedTrunk[0].commit.oid) : undefined) ??
          mainWtId;

        let prevId: string | null = forkAnchorId;
        let prevPos = posMap.get(forkAnchorId);

        if (showCommits) {
          const baseX = (prevPos?.x ?? commitStartX) + commitStepX * 0.75;
          traced.unique.forEach((row, cIdx) => {
            const cx = Math.min(tipBaseX - 138, baseX + cIdx * commitStepX);
            const cId = `commit:${row.commit.oid}`;
            if (!posMap.has(cId)) {
              posMap.set(cId, { x: cx, y: ty });
              commitAnchor.set(row.commit.oid, cId);
              const tags = tagsByOid.get(row.commit.oid) ?? [];
              nodes.push({
                id: cId,
                kind: { type: "commit", row },
                title: row.commit.shortOid,
                subtitle: row.commit.summary,
                trackIndex: trackIdx,
                x: cx,
                y: ty,
                width: 68,
                height: 52,
                color,
                isLive: false,
                isHead: row.commit.refs.includes("HEAD"),
                badges: showRemotesAndTags ? tags : [],
                searchTokens: `${row.commit.shortOid} ${row.commit.summary} ${row.commit.authorName}`.toLowerCase(),
              });
            }
            const targetPos = posMap.get(cId)!;
            if (prevId && prevPos) {
              edges.push({
                id: `wt-chain-${trackIdx}-${prevId}-${cId}`,
                fromId: prevId,
                toId: cId,
                x1: prevPos.x,
                y1: prevPos.y,
                x2: targetPos.x,
                y2: targetPos.y,
                kind: prevId === forkAnchorId ? "branchFork" : "commitChain",
                color,
              });
            }
            prevId = cId;
            prevPos = targetPos;
          });
        }

        const wtNodeId = `wt:${wt.path}`;
        posMap.set(wtNodeId, { x: tipBaseX, y: ty });
        if (wt.branch) branchAnchor.set(wt.branch, wtNodeId);

        const badges = ["WT"];
        if ((wt.dirtyCount ?? 0) > 0) badges.push(`${wt.dirtyCount}M`);
        if (live) badges.push("LIVE");
        if (wt.isDetached) badges.push("DETACHED");

        nodes.push({
          id: wtNodeId,
          kind: { type: "worktree", wt },
          title: wtLabel,
          subtitle: wtBasename(wt.path),
          trackIndex: trackIdx,
          x: tipBaseX,
          y: ty,
          width: 178,
          height: 64,
          color,
          isLive: live,
          isHead: wt.branch === summary.headRef,
          badges,
          searchTokens: `worktree tree ${wtLabel} ${wt.path}`.toLowerCase(),
        });

        if (prevId && prevPos) {
          edges.push({
            id: `wt-tip-${wtNodeId}`,
            fromId: prevId,
            toId: wtNodeId,
            x1: prevPos.x,
            y1: prevPos.y,
            x2: tipBaseX - 89,
            y2: ty,
            kind: "worktreeLink",
            color,
          });
        }

        if ((wt.dirtyCount ?? 0) > 0) {
          const dId = `dirty:${wt.path}`;
          const dx = tipBaseX + dirtyOffsetX;
          posMap.set(dId, { x: dx, y: ty });
          nodes.push({
            id: dId,
            kind: {
              type: "dirtyTree",
              worktreePath: wt.path,
              label: wtLabel,
              count: wt.dirtyCount ?? 0,
              isMain: false,
            },
            title: "Working Changes",
            subtitle: `${wt.dirtyCount} file(s) active`,
            trackIndex: trackIdx,
            x: dx,
            y: ty,
            width: 138,
            height: 52,
            color: "#FBBF24",
            isLive: live,
            isHead: false,
            badges: ["DIRTY"],
            searchTokens: `dirty working changes ${wtLabel}`.toLowerCase(),
          });
          edges.push({
            id: `edge-dirty-${wtNodeId}`,
            fromId: wtNodeId,
            toId: dId,
            x1: tipBaseX + 89,
            y1: ty,
            x2: dx - 69,
            y2: ty,
            kind: "dirtyLink",
            color: "#FBBF24",
          });
        }
      });
    }

    // Local Branches
    const prHeadSet = new Set(prs.map((p) => p.headRef));
    const localBranchCandidates = summary.localBranches
      .filter((b) => !wtBranches.has(b.name) && b.name !== trunkName)
      .sort((a, b) => {
        const aPr = prHeadSet.has(a.name) ? 1 : 0;
        const bPr = prHeadSet.has(b.name) ? 1 : 0;
        if (aPr !== bPr) return bPr - aPr;
        if (a.isHead !== b.isHead) return a.isHead ? -1 : 1;
        return (b.lastCommitEpoch ?? 0) - (a.lastCommitEpoch ?? 0);
      })
      .slice(0, 12);

    let renderedBranchCount = wtBranches.size;
    if (showBranches) {
      localBranchCandidates.forEach((br, bIdx) => {
        renderedBranchCount += 1;
        const trackIdx = nextTrackIdx++;
        const ty = topY + trackIdx * rowSpacing;
        const color = LANE_PALETTE[(bIdx + 2) % LANE_PALETTE.length];
        const stackNode = stackByName.get(br.name);
        const traced = traceUniqueBranch(br.targetOid);

        trackLabels.push({
          index: trackIdx,
          title: "BRANCH",
          subtitle: br.name,
          color,
          isLive: false,
          y: ty,
        });

        const forkAnchorId =
          (traced.forkOid ? commitAnchor.get(traced.forkOid) : undefined) ??
          (orderedTrunk[0] ? commitAnchor.get(orderedTrunk[0].commit.oid) : undefined) ??
          mainWtId;

        let prevId: string | null = forkAnchorId;
        let prevPos = posMap.get(forkAnchorId);

        if (showCommits) {
          const baseX = (prevPos?.x ?? commitStartX) + commitStepX * 0.75;
          traced.unique.forEach((row, cIdx) => {
            const cx = Math.min(tipBaseX - 138, baseX + cIdx * commitStepX);
            const cId = `commit:${row.commit.oid}`;
            if (!posMap.has(cId)) {
              posMap.set(cId, { x: cx, y: ty });
              commitAnchor.set(row.commit.oid, cId);
              nodes.push({
                id: cId,
                kind: { type: "commit", row },
                title: row.commit.shortOid,
                subtitle: row.commit.summary,
                trackIndex: trackIdx,
                x: cx,
                y: ty,
                width: 68,
                height: 52,
                color,
                isLive: false,
                isHead: row.commit.refs.includes("HEAD"),
                badges: [],
                searchTokens: `${row.commit.shortOid} ${row.commit.summary} ${row.commit.authorName}`.toLowerCase(),
              });
            }
            const targetPos = posMap.get(cId)!;
            if (prevId && prevPos) {
              edges.push({
                id: `br-chain-${trackIdx}-${prevId}-${cId}`,
                fromId: prevId,
                toId: cId,
                x1: prevPos.x,
                y1: prevPos.y,
                x2: targetPos.x,
                y2: targetPos.y,
                kind: prevId === forkAnchorId ? "branchFork" : "commitChain",
                color,
              });
            }
            prevId = cId;
            prevPos = targetPos;
          });
        }

        const brId = `branch:${br.name}`;
        posMap.set(brId, { x: tipBaseX, y: ty });
        branchAnchor.set(br.name, brId);

        const badges: string[] = [];
        if (br.isHead) badges.push("HEAD");
        if (traced.unique.length > 0) badges.push(`+${traced.unique.length}`);
        if (stackNode?.parentLinked && stackNode.parentBranch) badges.push(`↑ ${stackNode.parentBranch}`);

        nodes.push({
          id: brId,
          kind: {
            type: "branch",
            branch: br,
            aheadCount: traced.unique.length,
            stackParent: stackNode?.parentLinked ? stackNode.parentBranch : null,
          },
          title: br.name,
          subtitle: br.targetOid.slice(0, 7),
          trackIndex: trackIdx,
          x: tipBaseX,
          y: ty,
          width: 178,
          height: 58,
          color,
          isLive: false,
          isHead: br.isHead,
          badges,
          searchTokens: `branch ${br.name} ${stackNode?.parentBranch ?? ""}`.toLowerCase(),
        });

        if (prevId && prevPos) {
          edges.push({
            id: `br-tip-${brId}`,
            fromId: prevId,
            toId: brId,
            x1: prevPos.x,
            y1: prevPos.y,
            x2: tipBaseX - 89,
            y2: ty,
            kind: "branchFork",
            color,
          });
        }
      });
    }

    // Stacked branch parent -> child links
    for (const st of stacks) {
      if (!st.parentBranch || !st.parentLinked) continue;
      const pId = branchAnchor.get(st.parentBranch);
      const cId = branchAnchor.get(st.name);
      if (!pId || !cId) continue;
      const pPos = posMap.get(pId);
      const cPos = posMap.get(cId);
      if (!pPos || !cPos) continue;
      edges.push({
        id: `stack-${pId}-${cId}`,
        fromId: pId,
        toId: cId,
        x1: pPos.x,
        y1: pPos.y + 28,
        x2: cPos.x,
        y2: cPos.y - 28,
        kind: "stackLink",
        color: "#A855F7",
        label: `stacked +${st.aheadOfParent}`,
      });
    }

    // Stashes
    if (showRemotesAndTags) {
      stashes.slice(0, 4).forEach((st, sIdx) => {
        const anchorId = commitAnchor.get(st.oid) ?? mainWtId;
        const aPos = posMap.get(anchorId);
        if (!aPos) return;
        const sId = `stash:${st.reference}`;
        const sx = aPos.x + sIdx * 145;
        const sy = Math.max(38, aPos.y - 54);
        posMap.set(sId, { x: sx, y: sy });
        nodes.push({
          id: sId,
          kind: { type: "stash", stash: st },
          title: st.reference,
          subtitle: st.message,
          trackIndex: 0,
          x: sx,
          y: sy,
          width: 142,
          height: 46,
          color: "#F59E0B",
          isLive: false,
          isHead: false,
          badges: ["STASH"],
          searchTokens: `stash ${st.reference} ${st.message}`.toLowerCase(),
        });
        edges.push({
          id: `stash-edge-${sId}`,
          fromId: anchorId,
          toId: sId,
          x1: aPos.x,
          y1: aPos.y,
          x2: sx,
          y2: sy,
          kind: "stashAnchor",
          color: "#F59E0B",
        });
      });
    }

    // Origin PRs
    if (showPrs) {
      let extraPrOffset = 0;
      prs.slice(0, 14).forEach((pr, pIdx) => {
        const prId = `pr:${pr.number}`;
        let sourceId = branchAnchor.get(pr.headRef);

        if (!sourceId) {
          const trackIdx = nextTrackIdx + extraPrOffset++;
          const ty = topY + trackIdx * rowSpacing;
          const rBranchId = `remote-br:${pr.headRef}`;
          posMap.set(rBranchId, { x: tipBaseX, y: ty });
          branchAnchor.set(pr.headRef, rBranchId);
          sourceId = rBranchId;
          trackLabels.push({
            index: trackIdx,
            title: "ORIGIN BRANCH",
            subtitle: `origin/${pr.headRef}`,
            color: "#64748B",
            isLive: false,
            y: ty,
          });
          nodes.push({
            id: rBranchId,
            kind: {
              type: "branch",
              branch: {
                name: `origin/${pr.headRef}`,
                fullName: `refs/remotes/origin/${pr.headRef}`,
                targetOid: "",
                isHead: false,
                isRemote: true,
              },
              aheadCount: 0,
              stackParent: null,
            },
            title: `origin/${pr.headRef}`,
            subtitle: "Remote PR Head",
            trackIndex: trackIdx,
            x: tipBaseX,
            y: ty,
            width: 178,
            height: 54,
            color: "#64748B",
            isLive: false,
            isHead: false,
            badges: ["ORIGIN"],
            searchTokens: `origin ${pr.headRef} remote`.toLowerCase(),
          });
          if (showRemotesAndTags && remoteNames[0]) {
            const rPos = posMap.get(`remote:${remoteNames[0]}`);
            if (rPos) {
              edges.push({
                id: `rem-pr-br-${pr.number}`,
                fromId: `remote:${remoteNames[0]}`,
                toId: rBranchId,
                x1: rPos.x + 75,
                y1: rPos.y,
                x2: tipBaseX - 89,
                y2: ty,
                kind: "remoteSync",
                color: "#64748B",
              });
            }
          }
        }

        const sourcePos = posMap.get(sourceId) ?? { x: tipBaseX, y: topY + pIdx * 86 };
        const prY = sourcePos.y;
        posMap.set(prId, { x: prColumnX, y: prY });

        const checksUpper = (pr.checksState ?? "").toUpperCase();
        const prColor = pr.isDraft
          ? "#94A3B8"
          : checksUpper.includes("FAIL") || checksUpper.includes("ERROR")
            ? "#F43F5E"
            : checksUpper.includes("PEND") || checksUpper.includes("PROGRESS")
              ? "#FBBF24"
              : "#34D399";

        const badges = [pr.isDraft ? "DRAFT" : "OPEN PR"];
        if (pr.checksState) badges.push(pr.checksState);
        if ((pr.additions ?? 0) > 0 || (pr.deletions ?? 0) > 0) {
          badges.push(`+${pr.additions ?? 0} -${pr.deletions ?? 0}`);
        }

        const baseTarget = pr.baseRef || trunkName;
        nodes.push({
          id: prId,
          kind: { type: "pr", pr },
          title: `#${pr.number} ${pr.title}`,
          subtitle: `@${pr.author || "origin"} · ${pr.headRef} → ${baseTarget}`,
          trackIndex: pIdx,
          x: prColumnX,
          y: prY,
          width: 226,
          height: 68,
          color: prColor,
          isLive: false,
          isHead: false,
          badges,
          searchTokens: `pr #${pr.number} ${pr.title} ${pr.headRef} ${baseTarget} ${pr.author}`.toLowerCase(),
        });

        edges.push({
          id: `pr-src-${pr.number}`,
          fromId: sourceId,
          toId: prId,
          x1: sourcePos.x + 89,
          y1: sourcePos.y,
          x2: prColumnX - 113,
          y2: prY,
          kind: "prSource",
          color: prColor,
          label: `PR #${pr.number}`,
        });

        const targetId = branchAnchor.get(baseTarget) ?? mainWtId;
        const targetPos = posMap.get(targetId);
        if (targetPos) {
          edges.push({
            id: `pr-dst-${pr.number}`,
            fromId: prId,
            toId: targetId,
            x1: prColumnX + 113,
            y1: prY,
            x2: targetPos.x + 89,
            y2: targetPos.y + 10,
            kind: "prTarget",
            color: prColor,
            label: `→ ${baseTarget}`,
          });
        }
      });
    }

    const maxX = Math.max(960, ...nodes.map((n) => n.x + n.width / 2)) + 150;
    const maxY = Math.max(520, ...nodes.map((n) => n.y + n.height / 2)) + 90;
    const commitCount = nodes.filter((n) => n.kind.type === "commit").length;

    return {
      nodes,
      edges,
      trackLabels,
      width: maxX,
      height: maxY,
      stats: {
        trees: effectiveWts.length,
        branches: renderedBranchCount,
        prs: prs.length,
        commits: commitCount,
      },
    };
  }, [
    layout,
    liveActivityByWorktree,
    prs,
    showBranches,
    showCommits,
    showPrs,
    showRemotesAndTags,
    showWorktrees,
    stacks,
    stashes,
    summary,
    worktrees,
  ]);

  const activeFocusId = selectedNodeId;
  const shouldDimOthers = isolateFocus && activeFocusId !== null;
  const connectedIds = useMemo(() => {
    if (!activeFocusId) return new Set<string>();
    const ids = new Set<string>([activeFocusId]);
    for (const e of graph.edges) {
      if (e.fromId === activeFocusId) ids.add(e.toId);
      if (e.toId === activeFocusId) ids.add(e.fromId);
    }
    return ids;
  }, [activeFocusId, graph.edges]);

  const selectedNode = useMemo(
    () => graph.nodes.find((n) => n.id === selectedNodeId) ?? null,
    [graph.nodes, selectedNodeId]
  );

  const query = canvasSearch.trim().toLowerCase();

  const fitCanvas = () => {
    const rect = viewportRef.current?.getBoundingClientRect();
    const vw = Math.max(320, rect?.width ?? 900);
    const vh = Math.max(260, rect?.height ?? 600);
    const nextZoom = Math.max(0.38, Math.min(1.15, Math.min((vw - 40) / graph.width, (vh - 40) / graph.height)));
    setZoom(nextZoom);
    setPan({ x: 20, y: 20 });
  };

  const renderEdgePath = (e: CanvasEdge) => {
    const dx = Math.abs(e.x2 - e.x1);
    const dy = Math.abs(e.y2 - e.y1);
    if (dy < 2 && e.kind === "commitChain") {
      return `M ${e.x1} ${e.y1} L ${e.x2} ${e.y2}`;
    }
    if (e.kind === "prTarget") {
      const sweepX = Math.max(e.x1, e.x2) + Math.min(150, Math.max(70, dy * 0.35));
      return `M ${e.x1} ${e.y1} C ${sweepX} ${e.y1}, ${sweepX} ${e.y2}, ${e.x2} ${e.y2}`;
    }
    const ctrl = Math.max(46, dx * 0.45);
    return `M ${e.x1} ${e.y1} C ${e.x1 + ctrl} ${e.y1}, ${e.x2 - ctrl} ${e.y2}, ${e.x2} ${e.y2}`;
  };

  const iconForNode = (kind: NodeKind) => {
    switch (kind.type) {
      case "remote":
        return <Cloud size={11} />;
      case "worktree":
        return kind.wt.isMain ? <Home size={11} /> : <Layers size={11} />;
      case "branch":
        return <GitBranch size={11} />;
      case "commit":
        return <GitCommitHorizontal size={11} />;
      case "dirtyTree":
        return <Pencil size={11} />;
      case "pr":
        return <GitPullRequest size={11} />;
      case "stash":
        return <Archive size={11} />;
    }
  };

  return (
    <div className="constellation-canvas-shell">
      <div className="constellation-canvas-main">
        {/* Top Canvas HUD */}
        <div className="canvas-toolbar">
          <div style={{ display: "flex", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
            <Sparkles size={14} color="var(--accent-coral)" />
            <strong>Constellation Canvas</strong>
            <div style={{ display: "flex", alignItems: "center", gap: 4 }}>
              {[
                { label: "Trees", count: graph.stats.trees, active: showWorktrees, color: "#A855F7", toggle: () => setShowWorktrees((v) => !v) },
                { label: "Branches", count: graph.stats.branches, active: showBranches, color: "#38BDF8", toggle: () => setShowBranches((v) => !v) },
                { label: "PRs", count: graph.stats.prs, active: showPrs, color: "#34D399", toggle: () => setShowPrs((v) => !v) },
                { label: "Commits", count: graph.stats.commits, active: showCommits, color: "#FB923C", toggle: () => setShowCommits((v) => !v) },
                { label: "Origin", count: summary?.remotes.length ?? 0, active: showRemotesAndTags, color: "#F59E0B", toggle: () => setShowRemotesAndTags((v) => !v) },
              ].map((chip) => (
                <button
                  key={chip.label}
                  type="button"
                  className="chip-btn"
                  style={{
                    display: "inline-flex",
                    alignItems: "center",
                    gap: 4,
                    fontSize: 10.5,
                    borderColor: chip.active ? `${chip.color}88` : undefined,
                    background: chip.active ? `${chip.color}22` : undefined,
                    color: chip.active ? "var(--text-primary)" : "var(--text-muted)",
                  }}
                  onClick={chip.toggle}
                >
                  <span
                    className="pr-check-dot"
                    style={{ background: chip.active ? chip.color : "#64748b" }}
                  />
                  <span>{chip.label}</span>
                  <strong className="mono" style={{ fontSize: 9.5, color: chip.active ? chip.color : undefined }}>
                    {chip.count}
                  </strong>
                </button>
              ))}
            </div>
          </div>

          <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
            <Search size={13} color="var(--text-muted)" />
            <input
              className="repo-input"
              style={{ width: 155, padding: "4px 8px", fontSize: 11 }}
              placeholder="Filter canvas..."
              value={canvasSearch}
              onChange={(e) => setCanvasSearch(e.target.value)}
            />
            <div className="mode-tabs" style={{ padding: 2, gap: 2 }}>
              <button
                type="button"
                className="btn-icon"
                title="Zoom Out"
                onClick={() => setZoom((z) => Math.max(0.35, +(z - 0.15).toFixed(2)))}
              >
                <Minus size={12} />
              </button>
              <span className="mono" style={{ fontSize: 10.5, padding: "0 4px", color: "var(--text-secondary)" }}>
                {Math.round(zoom * 100)}%
              </span>
              <button
                type="button"
                className="btn-icon"
                title="Zoom In"
                onClick={() => setZoom((z) => Math.min(2.2, +(z + 0.15).toFixed(2)))}
              >
                <Plus size={12} />
              </button>
              <button
                type="button"
                className="btn"
                style={{ padding: "2px 7px", fontSize: 10.5 }}
                title="Fit constellation to viewport"
                onClick={fitCanvas}
              >
                <Maximize2 size={10} /> Fit
              </button>
            </div>
            <button type="button" className="btn-icon" title="Refresh Constellation" onClick={onRefresh}>
              <RefreshCw size={13} />
            </button>
            {selectedNodeId && (
              <button
                type="button"
                className={`btn ${isolateFocus ? "btn-active" : ""}`}
                style={{ padding: "3px 8px", fontSize: 10.5 }}
                onClick={() => setIsolateFocus((v) => !v)}
                title="Dim unrelated nodes and isolate connected subgraph"
              >
                Isolate
              </button>
            )}
            <button
              type="button"
              className={`btn-icon ${inspectorOpen || selectedNode ? "btn-active" : ""}`}
              title={inspectorOpen || selectedNode ? "Hide Inspector" : "Show Inspector"}
              onClick={() => {
                if (inspectorOpen || selectedNode) {
                  setInspectorOpen(false);
                  setSelectedNodeId(null);
                } else {
                  setInspectorOpen(true);
                }
              }}
            >
              <Layers size={13} />
            </button>
          </div>
        </div>

        {/* Pan/Zoom Viewport */}
        <div
          ref={viewportRef}
          className="constellation-viewport"
          onMouseDown={(e) => {
            if ((e.target as HTMLElement).closest(".constellation-node")) return;
            panDragRef.current = {
              startX: e.clientX,
              startY: e.clientY,
              origX: pan.x,
              origY: pan.y,
            };
          }}
          onMouseMove={(e) => {
            if (!panDragRef.current) return;
            const dx = e.clientX - panDragRef.current.startX;
            const dy = e.clientY - panDragRef.current.startY;
            setPan({ x: panDragRef.current.origX + dx, y: panDragRef.current.origY + dy });
          }}
          onMouseUp={() => {
            panDragRef.current = null;
          }}
          onMouseLeave={() => {
            panDragRef.current = null;
          }}
          onDoubleClick={(e) => {
            if (!(e.target as HTMLElement).closest(".constellation-node")) fitCanvas();
          }}
          onClick={(e) => {
            if (!(e.target as HTMLElement).closest(".constellation-node")) {
              setSelectedNodeId(null);
              setIsolateFocus(false);
              setInspectorOpen(false);
            }
          }}
          onWheel={(e) => {
            if (e.ctrlKey || e.metaKey) {
              e.preventDefault();
              const delta = e.deltaY < 0 ? 0.1 : -0.1;
              setZoom((z) => Math.max(0.35, Math.min(2.2, +(z + delta).toFixed(2))));
            } else {
              setPan((p) => ({ x: p.x - e.deltaX * 0.6, y: p.y - e.deltaY * 0.6 }));
            }
          }}
        >
          <div
            className="constellation-world"
            style={{
              width: graph.width,
              height: graph.height,
              transform: `translate(${pan.x}px, ${pan.y}px) scale(${zoom})`,
              transformOrigin: "0 0",
            }}
          >
            <svg width={graph.width} height={graph.height} className="constellation-svg">
              {/* Parallel Track Swimlanes */}
              {graph.trackLabels.map((track) => (
                <rect
                  key={`track-${track.index}`}
                  x={20}
                  y={track.y - 44}
                  width={Math.max(graph.width - 40, 900)}
                  height={88}
                  rx={14}
                  fill={track.color}
                  fillOpacity={track.isLive ? 0.08 : 0.035}
                  stroke={track.color}
                  strokeOpacity={track.isLive ? 0.35 : 0.14}
                  strokeDasharray={track.isLive ? undefined : "5 4"}
                  strokeWidth={1}
                />
              ))}

              {/* Edges */}
              {graph.edges.map((edge) => {
                const isConnected =
                  activeFocusId !== null && connectedIds.has(edge.fromId) && connectedIds.has(edge.toId);
                const opacity = shouldDimOthers ? (isConnected ? 0.96 : 0.14) : isConnected ? 0.98 : 0.74;
                const dash =
                  edge.kind === "remoteSync"
                    ? "5 4"
                    : edge.kind === "prTarget"
                      ? "6 3"
                      : edge.kind === "stackLink"
                        ? "3 3"
                        : undefined;
                const d = renderEdgePath(edge);
                return (
                  <g key={edge.id} opacity={opacity}>
                    {(activeFocusId === null || isConnected) &&
                      (edge.kind === "prSource" || edge.kind === "worktreeLink" || edge.kind === "stackLink") && (
                        <path d={d} fill="none" stroke={edge.color} strokeWidth={6} strokeOpacity={isConnected ? 0.28 : 0.18} />
                      )}
                    <path
                      d={d}
                      fill="none"
                      stroke={edge.color}
                      strokeWidth={isConnected ? 2.6 : 2.0}
                      strokeDasharray={dash}
                    />
                    <circle cx={edge.x2} cy={edge.y2} r={3} fill={edge.color} />
                  </g>
                );
              })}
            </svg>

            {/* Track Labels */}
            {graph.trackLabels.map((track) => (
              <div
                key={`lbl-${track.index}`}
                className="constellation-track-pill"
                style={{ left: 32, top: track.y - 40, borderColor: `${track.color}44` }}
              >
                {track.isLive && <span className="pr-check-dot" style={{ background: "#34D399" }} />}
                <strong style={{ color: track.color }}>{track.title}</strong>
                <span className="mono">{track.subtitle}</span>
              </div>
            ))}

            {/* Nodes */}
            {graph.nodes.map((node) => {
              const matchesSearch = !query || node.searchTokens.includes(query);
              const isSelected = selectedNodeId === node.id;
              const isHovered = hoveredNodeId === node.id;
              const isConnected = !shouldDimOthers || connectedIds.has(node.id);
              const opacity = !matchesSearch ? 0.2 : isConnected ? 1 : 0.28;

              if (node.kind.type === "commit") {
                const row = node.kind.row;
                return (
                  <div
                    key={node.id}
                    className={`constellation-node constellation-commit-node ${isSelected ? "selected" : ""}`}
                    style={{
                      left: node.x - node.width / 2,
                      top: node.y - node.height / 2,
                      width: node.width,
                      height: node.height,
                      opacity,
                    }}
                    title={`${row.commit.shortOid}: ${row.commit.summary} (${row.commit.authorName})`}
                    onMouseEnter={() => setHoveredNodeId(node.id)}
                    onMouseLeave={() => setHoveredNodeId((prev) => (prev === node.id ? null : prev))}
                    aria-label={`Commit ${row.commit.shortOid}: ${row.commit.summary}`}
                    {...clickable(() => {
                      setSelectedNodeId(node.id);
                      setInspectorOpen(true);
                      onSelectCommit(row.commit.oid);
                    })}
                  >
                    <span
                      className="constellation-star-dot"
                      style={{
                        borderColor: isSelected ? "var(--text-primary)" : node.color,
                        background: row.commit.parents.length > 1 ? "var(--bg-obsidian)" : node.color,
                        boxShadow: node.isHead || isSelected ? `0 0 12px ${node.color}` : undefined,
                      }}
                    />
                    <span className="mono" style={{ fontSize: 9.5, color: "var(--text-secondary)" }}>
                      {row.commit.shortOid}
                    </span>
                    {node.badges[0] && (
                      <span className="badge badge-coral" style={{ fontSize: 8.5, padding: "0 4px" }}>
                        {node.badges[0]}
                      </span>
                    )}
                  </div>
                );
              }

              return (
                <div
                  key={node.id}
                  className={`constellation-node constellation-card-node ${isSelected || isHovered ? "selected" : ""}`}
                  style={{
                    left: node.x - node.width / 2,
                    top: node.y - node.height / 2,
                    width: node.width,
                    height: node.height,
                    opacity,
                    borderColor: isSelected ? "var(--text-primary)" : isHovered ? node.color : node.isLive ? "#34D399" : `${node.color}aa`,
                    boxShadow: isSelected || isHovered || node.isLive ? `0 0 14px ${node.color}44` : undefined,
                  }}
                  onMouseEnter={() => setHoveredNodeId(node.id)}
                  onMouseLeave={() => setHoveredNodeId((prev) => (prev === node.id ? null : prev))}
                  {...clickable(() => {
                    setSelectedNodeId(node.id);
                    setInspectorOpen(true);
                  })}
                >
                  <div className="constellation-card-top">
                    <span style={{ color: node.color, display: "inline-flex" }}>{iconForNode(node.kind)}</span>
                    <span className="constellation-card-title">{node.title}</span>
                    {node.isLive && <span className="pr-check-dot" style={{ background: "#34D399" }} />}
                  </div>
                  {node.subtitle && (
                    <div className="constellation-card-sub mono">{node.subtitle}</div>
                  )}
                  {node.badges.length > 0 && (
                    <div className="constellation-card-badges">
                      {node.badges.slice(0, 3).map((b) => (
                        <span
                          key={b}
                          className="constellation-pill"
                          style={{ color: node.color, background: `${node.color}22` }}
                        >
                          {b}
                        </span>
                      ))}
                    </div>
                  )}
                </div>
              );
            })}
          </div>

          {!summary && (
            <div className="constellation-empty">
              Open a repository to render its dynamic Constellation Canvas.
            </div>
          )}

          {/* Legend */}
          <div className="constellation-legend">
            <span><i style={{ background: "#F59E0B" }} /> Origin</span>
            <span><i style={{ background: "#A855F7" }} /> Parallel Trees</span>
            <span><i style={{ background: "#38BDF8" }} /> Branches</span>
            <span><i style={{ background: "#34D399" }} /> Origin PRs</span>
            <span><i style={{ background: "#FB923C" }} /> Commits &amp; Live</span>
            <span style={{ color: "var(--text-muted)" }}>Drag to pan · Ctrl+Wheel/Buttons to zoom · Double-click to fit</span>
          </div>
        </div>
      </div>

      {/* Right Constellation Inspector */}
      {(inspectorOpen || selectedNode) && (
        <aside className="inspector">
          <div className="section-header">
            <span>Constellation Inspector</span>
            <div style={{ display: "flex", alignItems: "center", gap: 4 }}>
              {selectedNode && (
                <button
                  type="button"
                  className={`btn ${isolateFocus ? "btn-active" : ""}`}
                  style={{ padding: "2px 7px", fontSize: 10 }}
                  onClick={() => setIsolateFocus((v) => !v)}
                >
                  Isolate
                </button>
              )}
              <button
                type="button"
                className="btn-icon"
                title="Close Inspector"
                onClick={() => {
                  setSelectedNodeId(null);
                  setIsolateFocus(false);
                  setInspectorOpen(false);
                }}
              >
                <X size={12} />
              </button>
            </div>
          </div>

          {!selectedNode ? (
            <div className="card" style={{ fontSize: 11.5, color: "var(--text-secondary)" }}>
              <strong style={{ color: "var(--text-primary)", display: "block", marginBottom: 4 }}>
                Repository Topology Overview
              </strong>
              Click any worktree, branch, commit star, remote hub, or Origin PR on the canvas to inspect its connections and run actions.
              <div style={{ display: "flex", gap: 6, marginTop: 10, flexWrap: "wrap" }}>
                <span className="badge badge-violet">{graph.stats.trees} Trees</span>
                <span className="badge badge-emerald">{graph.stats.prs} PRs</span>
                <span className="badge badge-coral">{graph.stats.branches} Branches</span>
              </div>
            </div>
          ) : (
            <>
              <div className="card" style={{ display: "flex", flexDirection: "column", gap: 8 }}>
                <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
                  <span style={{ color: selectedNode.color }}>{iconForNode(selectedNode.kind)}</span>
                  <strong style={{ fontSize: 13 }}>{selectedNode.title}</strong>
                </div>
                {selectedNode.subtitle && (
                  <div className="mono" style={{ fontSize: 11, color: "var(--text-secondary)", wordBreak: "break-all" }}>
                    {selectedNode.subtitle}
                  </div>
                )}

                {selectedNode.kind.type === "worktree" && (
                  <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                    <button
                      className="btn btn-primary"
                      style={{ fontSize: 11 }}
                      onClick={() => {
                        const wt = (selectedNode.kind as Extract<NodeKind, { type: "worktree" }>).wt;
                        onFocusWorktree(wt.path, wt.isMain, "live");
                      }}
                    >
                      Focus in Live
                    </button>
                    <button
                      className="btn"
                      style={{ fontSize: 11 }}
                      onClick={() => {
                        const wt = (selectedNode.kind as Extract<NodeKind, { type: "worktree" }>).wt;
                        onFocusWorktree(wt.path, wt.isMain, "history");
                      }}
                    >
                      Git History
                    </button>
                    <button
                      className="btn"
                      style={{ fontSize: 11 }}
                      onClick={() =>
                        onOpenTerminal((selectedNode.kind as Extract<NodeKind, { type: "worktree" }>).wt.path)
                      }
                    >
                      <Terminal size={11} /> Terminal
                    </button>
                  </div>
                )}

                {selectedNode.kind.type === "branch" && (() => {
                  const brKind = selectedNode.kind;
                  return (
                    <div style={{ display: "flex", flexDirection: "column", gap: 6 }}>
                      {brKind.stackParent && (
                        <div style={{ fontSize: 11, color: "#A855F7" }}>
                          Stacked on: <strong className="mono">{brKind.stackParent}</strong>
                        </div>
                      )}
                      {!brKind.branch.isRemote && (
                        <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                          {!brKind.branch.isHead && (
                            <button
                              className="btn btn-primary"
                              style={{ fontSize: 11 }}
                              onClick={() => onCheckoutBranch(brKind.branch.name)}
                            >
                              Checkout
                            </button>
                          )}
                          <button
                            className="btn"
                            style={{ fontSize: 11 }}
                            onClick={() => onSpawnWorktree(brKind.branch.name)}
                          >
                            <Plus size={11} /> Spawn Worktree
                          </button>
                        </div>
                      )}
                    </div>
                  );
                })()}

                {selectedNode.kind.type === "pr" && (() => {
                  const pr = selectedNode.kind.pr;
                  return (
                    <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                      <button
                        className="btn btn-primary"
                        style={{ fontSize: 11 }}
                        onClick={() => onOpenPrTab(pr.number)}
                      >
                        Open PR
                      </button>
                      <button
                        className="btn"
                        style={{ fontSize: 11 }}
                        onClick={() => onOpenPrWorktree(pr)}
                      >
                        <Layers size={11} /> PR Worktree
                      </button>
                    </div>
                  );
                })()}

                {selectedNode.kind.type === "commit" && (() => {
                  const row = selectedNode.kind.row;
                  return (
                    <div style={{ display: "flex", flexDirection: "column", gap: 6 }}>
                      <div style={{ fontSize: 11, color: "var(--text-secondary)" }}>
                        {row.commit.authorName} &lt;{row.commit.authorEmail}&gt;
                      </div>
                      <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                        <button className="btn" style={{ fontSize: 11 }} onClick={() => onCherryPick(row.commit.oid)}>
                          Cherry-pick
                        </button>
                        <button className="btn" style={{ fontSize: 11 }} onClick={() => onRevertCommit(row.commit.oid)}>
                          Revert
                        </button>
                        <button className="btn btn-primary" style={{ fontSize: 11 }} onClick={() => onOpenHistoryCommit(row.commit.oid)}>
                          Open in History
                        </button>
                      </div>
                    </div>
                  );
                })()}

                {selectedNode.kind.type === "dirtyTree" && (() => {
                  const d = selectedNode.kind;
                  return (
                    <div style={{ display: "flex", gap: 6 }}>
                      <button
                        className="btn btn-primary"
                        style={{ fontSize: 11 }}
                        onClick={() => onFocusWorktree(d.worktreePath, d.isMain, "live")}
                      >
                        Open Live
                      </button>
                      <button
                        className="btn"
                        style={{ fontSize: 11 }}
                        onClick={() => onFocusWorktree(d.worktreePath, d.isMain, "staging")}
                      >
                        Staging
                      </button>
                    </div>
                  );
                })()}

                {selectedNode.kind.type === "stash" && (() => {
                  const st = selectedNode.kind.stash;
                  return (
                    <div style={{ display: "flex", gap: 6 }}>
                      <button className="btn btn-primary" style={{ fontSize: 11 }} onClick={() => onApplyStash(st.reference)}>
                        Apply &amp; Pop
                      </button>
                      <button className="btn" style={{ fontSize: 11 }} onClick={() => onDropStash(st.reference)}>
                        Drop
                      </button>
                    </div>
                  );
                })()}

                {selectedNode.kind.type === "remote" && (
                  <button className="btn btn-primary" style={{ fontSize: 11 }} onClick={onFetchRemotes}>
                    Fetch Remotes
                  </button>
                )}
              </div>

              <div className="card">
                <div className="section-header" style={{ marginBottom: 6 }}>
                  <span>Connections</span>
                </div>
                <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
                  {graph.edges
                    .filter((e) => e.fromId === selectedNode.id || e.toId === selectedNode.id)
                    .slice(0, 12)
                    .map((edge) => {
                      const otherId = edge.fromId === selectedNode.id ? edge.toId : edge.fromId;
                      const other = graph.nodes.find((n) => n.id === otherId);
                      return (
                        <div
                          key={edge.id}
                          className="list-item"
                          style={{ cursor: "pointer" }}
                          onClick={() => other && setSelectedNodeId(other.id)}
                        >
                          <span style={{ display: "flex", alignItems: "center", gap: 6, minWidth: 0 }}>
                            <span className="pr-check-dot" style={{ background: edge.color }} />
                            <span className="mono" style={{ fontSize: 10, color: "var(--text-muted)" }}>
                              {edge.fromId === selectedNode.id ? "→" : "←"}
                            </span>
                            <span className="file-label">{other?.title ?? otherId}</span>
                          </span>
                          {edge.label && (
                            <span className="mono" style={{ fontSize: 10, color: "var(--text-muted)" }}>
                              {edge.label}
                            </span>
                          )}
                        </div>
                      );
                    })}
                </div>
              </div>

              {selectedNode.kind.type === "commit" &&
                commitDetail &&
                commitDetail.commit.oid === selectedNode.kind.row.commit.oid && (
                  <div className="card">
                    <div className="section-header" style={{ marginBottom: 6 }}>
                      <span>Changed Files ({commitDetail.files.length})</span>
                    </div>
                    <div style={{ display: "flex", flexDirection: "column", gap: 3 }}>
                      {commitDetail.files.slice(0, 14).map((f) => (
                        <div key={f.path} className="list-item">
                          <span className="file-label mono" style={{ fontSize: 10.5 }}>
                            {f.path}
                          </span>
                          <span className="mono" style={{ fontSize: 10, color: "#34D399" }}>
                            +{f.additions} -{f.deletions}
                          </span>
                        </div>
                      ))}
                    </div>
                  </div>
                )}
            </>
          )}
        </aside>
      )}
    </div>
  );
};
