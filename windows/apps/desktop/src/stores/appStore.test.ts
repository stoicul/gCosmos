import { beforeEach, describe, expect, it } from "vitest";
import { useAppStore } from "./appStore";
import type { GitCommandEvent, GraphLayout, RepoSummary } from "../bridge/types";

const sampleSummary: RepoSummary = {
  rootPath: "D:\\development\\tCosmos",
  gitDir: "D:\\development\\tCosmos\\.git",
  repoName: "tCosmos",
  headRef: "main",
  headOid: "abc1234",
  isDetached: false,
  localBranches: [],
  remoteBranches: [],
  tags: [],
  remotes: ["origin"],
  dirtyCount: 1,
  untrackedCount: 0,
  hasIndexLock: false,
};

const sampleLayout: GraphLayout = {
  maxLanes: 1,
  rows: [
    {
      lane: 0,
      colorIndex: 0,
      edges: [],
      commit: {
        oid: "abc1234567890",
        shortOid: "abc1234",
        parents: [],
        authorName: "Alice",
        authorEmail: "alice@example.com",
        timestampEpoch: 1700000000,
        summary: "Initial commit",
        refs: ["HEAD", "main"],
      },
    },
  ],
};

const sampleEvent: GitCommandEvent = {
  id: "cmd-1",
  program: "git",
  argsRedacted: ["merge-tree", "--write-tree", "main", "feat"],
  cwd: "D:\\development\\tCosmos",
  durationMs: 14,
  exitCode: 0,
  stdoutPreview: "tree123",
  stderrPreview: "",
  timestampUtc: "2026-12-16T18:00:00Z",
};

describe("useAppStore", () => {
  beforeEach(() => {
    useAppStore.setState({
      summary: null,
      layout: null,
      macroCapsules: [],
      workingTree: [],
      stashes: [],
      lanes: [],
      snapshots: [],
      activeOperation: "none",
      conflictedFiles: [],
      selectedCommitOid: null,
      commandEvents: [],
      dryRunPreview: null,
      tapeExpanded: false,
      activeView: "constellation",
      zoomOrbit: "standard",
      expandedCapsuleIds: [],
      zenDiff: false,
      diffViewMode: "unified",
    });
  });

  it("records observatory payload, conflicts, lanes, snapshots, and auto-selects top commit", () => {
    useAppStore.getState().setObservatoryData(
      sampleSummary,
      sampleLayout,
      [],
      [],
      [{ index: 0, reference: "stash@{0}", message: "wip", oid: "111" }],
      [
        {
          id: "lane-a",
          name: "Bucket A",
          kind: "bucket",
          color: "#FB923C",
          draftSummary: "",
          draftBody: "",
          files: ["src/a.ts"],
        },
      ],
      [
        {
          id: "snap-1",
          timestampUtc: "2026-12-16T18:00:00Z",
          actionLabel: "Before commit",
          headRef: "main",
          headOid: "abc1234",
          worktreeTreeOid: "def5678",
          snapshotRef: "refs/gcosmos/snapshots/snap-1",
          dirtyCount: 1,
        },
      ],
      "merge",
      ["src/app.ts"],
      [sampleEvent]
    );
    const state = useAppStore.getState();
    expect(state.summary?.repoName).toBe("tCosmos");
    expect(state.selectedCommitOid).toBe("abc1234567890");
    expect(state.activeOperation).toBe("merge");
    expect(state.conflictedFiles).toEqual(["src/app.ts"]);
    expect(state.lanes).toHaveLength(1);
    expect(state.snapshots).toHaveLength(1);
  });

  it("switches views, zoom orbits, expands capsules, and updates dry-run state", () => {
    useAppStore.getState().setZoomOrbit("macro");
    useAppStore.getState().toggleCapsuleExpanded("capsule-1-4");
    useAppStore.getState().setActiveView("conflicts");
    useAppStore.getState().setExposeOpen(true);
    useAppStore.getState().setDryRunPreview(
      {
        baseRef: "main",
        headRef: "feat",
        outcome: { kind: "cleanMerge", treeOid: "deadbeef" },
        durationMs: 14,
      },
      sampleEvent
    );

    const state = useAppStore.getState();
    expect(state.zoomOrbit).toBe("macro");
    expect(state.activeView).toBe("conflicts");
    expect(state.exposeOpen).toBe(true);
    expect(state.expandedCapsuleIds).toEqual(["capsule-1-4"]);
    expect(state.dryRunPreview?.outcome.kind).toBe("cleanMerge");
  });
});
