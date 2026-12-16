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
      workingTree: [],
      selectedCommitOid: null,
      commandEvents: [],
      dryRunPreview: null,
      tapeExpanded: false,
    });
  });

  it("records observatory payload and auto-selects top commit", () => {
    useAppStore.getState().setObservatoryData(sampleSummary, sampleLayout, [], [sampleEvent]);
    const state = useAppStore.getState();
    expect(state.summary?.repoName).toBe("tCosmos");
    expect(state.selectedCommitOid).toBe("abc1234567890");
    expect(state.commandEvents).toHaveLength(1);
  });

  it("prepends dry-run command events and toggles tape", () => {
    useAppStore.getState().setDryRunPreview(
      {
        baseRef: "main",
        headRef: "feat",
        outcome: { kind: "cleanMerge", treeOid: "deadbeef" },
        durationMs: 14,
      },
      sampleEvent
    );
    useAppStore.getState().toggleTape();

    const state = useAppStore.getState();
    expect(state.dryRunPreview?.outcome.kind).toBe("cleanMerge");
    expect(state.commandEvents[0]?.id).toBe("cmd-1");
    expect(state.tapeExpanded).toBe(true);
  });
});
