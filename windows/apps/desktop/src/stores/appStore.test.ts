import { beforeEach, describe, expect, it } from "vitest";
import { DEFAULT_APP_SETTINGS, useAppStore } from "./appStore";
import type { GitCommandEvent, GraphLayout, RepoSummary } from "../bridge/types";
import { stepSnowAccumulation } from "../components/AmbientEffectOverlay";
import {
  normalizeProjectKey,
  resolveEffectiveAppearance,
} from "../features/settings/themes";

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
      settings: DEFAULT_APP_SETTINGS,
      reposByFolderId: {},
      workspaceRepos: [],
      updateStatus: { state: "idle" },
      activeProjectRoot: null,
      worktreesByProject: {},
      prsByProject: {},
      activeTabByProject: {},
      closedPrNumbersByProject: {},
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

  it("resolves per-project appearance overrides, Windows path normalization, and worktree inheritance", () => {
    useAppStore.getState().updateSettings({
      theme: "gcosmos-obsidian",
      surfaceOpacity: 0.95,
      ambientEffect: "none",
    });

    useAppStore.getState().setProjectAppearance("D:\\development\\tCosmos\\", {
      themeId: "tokyo-night",
      accentColor: "#38bdf8",
      surfaceOpacity: 0.78,
      ambientEffect: "snowfall",
    });

    const settings = useAppStore.getState().settings;
    expect(normalizeProjectKey("D:\\development\\tCosmos\\")).toBe("d:/development/tcosmos");

    // Project itself uses its custom override
    const projApp = resolveEffectiveAppearance(settings, "d:/development/tCosmos");
    expect(projApp.theme.id).toBe("tokyo-night");
    expect(projApp.accentPrimary).toBe("#38bdf8");
    expect(projApp.surfaceOpacity).toBeCloseTo(0.78, 2);
    expect(projApp.ambientEffect).toBe("snowfall");
    expect(projApp.hasProjectOverride).toBe(true);

    // Linked worktree without its own override inherits parent project appearance
    const wtApp = resolveEffectiveAppearance(
      settings,
      "D:\\development\\tCosmos",
      "D:\\development\\tCosmos-wt"
    );
    expect(wtApp.theme.id).toBe("tokyo-night");
    expect(wtApp.accentPrimary).toBe("#38bdf8");

    // Other project falls back to global settings
    const otherApp = resolveEffectiveAppearance(settings, "D:\\development\\LocalCosmos");
    expect(otherApp.theme.id).toBe("gcosmos-obsidian");
    expect(otherApp.surfaceOpacity).toBeCloseTo(0.95, 2);
    expect(otherApp.hasProjectOverride).toBe(false);
  });

  it("switches ambient modes with or without full preset and manages per-project PR and worktree tabs", () => {
    // Effect-only switch preserves current theme
    useAppStore.getState().applyAmbientMode("snowfall", false);
    let st = useAppStore.getState();
    expect(st.settings.ambientEffect).toBe("snowfall");
    expect(st.settings.theme).toBe("gcosmos-obsidian");

    // Full preset switch applies Winter Frost + Acrylic + Snowfall
    useAppStore.getState().applyAmbientMode("snowfall", true);
    st = useAppStore.getState();
    expect(st.settings.theme).toBe("winter-frost");
    expect(st.settings.ambientEffect).toBe("snowfall");
    expect(st.settings.backdropEffect).toBe("acrylic");
    expect(st.settings.translucentChrome).toBe(true);

    // Resetting mode preset restores standard defaults
    useAppStore.getState().applyAmbientMode("none", true);
    st = useAppStore.getState();
    expect(st.settings.theme).toBe("gcosmos-obsidian");
    expect(st.settings.ambientEffect).toBe("none");
    expect(st.settings.backdropEffect).toBe("none");
    expect(st.settings.translucentChrome).toBe(false);

    const root = "D:\\development\\gCosmos";
    useAppStore.getState().setActiveProjectRoot(root);
    useAppStore.getState().setProjectPrs(root, [
      {
        number: 42,
        title: "Add tabs",
        state: "OPEN",
        headRef: "feat/tabs",
        author: "alice",
        url: "https://github.com/org/repo/pull/42",
        checksState: "SUCCESS",
      },
    ]);
    useAppStore.getState().setActiveProjectTab(root, { kind: "pr", number: 42 });
    st = useAppStore.getState();
    expect(st.activeTabByProject[normalizeProjectKey(root)]).toEqual({
      kind: "pr",
      number: 42,
    });

    // Closing active PR tab falls back to main tab and records closed number
    useAppStore.getState().closePrTab(root, 42);
    st = useAppStore.getState();
    expect(st.activeTabByProject[normalizeProjectKey(root)]).toEqual({ kind: "main" });
    expect(st.closedPrNumbersByProject[normalizeProjectKey(root)]).toEqual([42]);

    useAppStore.getState().reopenAllPrTabs(root);
    expect(useAppStore.getState().closedPrNumbersByProject[normalizeProjectKey(root)]).toEqual([]);
  });

  it("piles up snowdrift when idle and melts when busy", () => {
    let accum = 0;
    for (let i = 0; i < 40; i++) {
      accum = stepSnowAccumulation(accum, 0, false, 0.1);
    }
    expect(accum).toBeGreaterThan(0.15);

    const afterBusy = stepSnowAccumulation(accum, 0.8, true, 0.25);
    expect(afterBusy).toBeLessThan(accum);
  });

  it("manages multi-folder Spaces, deduplicates flattened repos, and tracks update status", () => {
    useAppStore.getState().updateSettings({
      workspaceFolders: [
        {
          id: "sp-a",
          name: "Personal",
          path: "D:\\personal",
          maxDepth: 3,
          isCollapsed: false,
        },
      ],
    });
    useAppStore.getState().addWorkspaceFolder("D:\\clients", "Clients", 2);
    let st = useAppStore.getState();
    expect(st.settings.workspaceFolders).toHaveLength(2);
    expect(st.settings.workspaceFolders[1]?.maxDepth).toBe(2);

    const clientsId = st.settings.workspaceFolders[1]!.id;
    useAppStore.getState().toggleWorkspaceFolderCollapsed(clientsId);
    expect(
      useAppStore.getState().settings.workspaceFolders[1]?.isCollapsed
    ).toBe(true);

    useAppStore.getState().setReposByFolderId({
      "sp-a": [sampleSummary],
      [clientsId]: [
        sampleSummary,
        {
          ...sampleSummary,
          rootPath: "D:\\clients\\acme\\site",
          repoName: "site",
        },
      ],
    });
    st = useAppStore.getState();
    expect(st.workspaceRepos).toHaveLength(2);

    useAppStore.getState().removeWorkspaceFolder(clientsId);
    expect(useAppStore.getState().settings.workspaceFolders).toHaveLength(1);
    expect(useAppStore.getState().workspaceRepos).toHaveLength(1);

    useAppStore.getState().setUpdateStatus({
      state: "available",
      release: {
        version: "0.4.0",
        tagName: "v0.4.0",
        releaseNotes: "Spaces + Auto-Updater",
        htmlUrl: "https://github.com/stoicul/gCosmos/releases/tag/v0.4.0",
        assetName: "gcosmos-desktop.exe",
        downloadUrl: "https://github.com/stoicul/gCosmos/releases/download/v0.4.0/gcosmos-desktop.exe",
        assetSize: 12_000_000,
      },
    });
    const upd = useAppStore.getState().updateStatus;
    expect(upd.state).toBe("available");
    if (upd.state === "available") {
      expect(upd.release.version).toBe("0.4.0");
    }
  });

  it("persists liveFollowEnabled, graphScope, zoomOrbit, inspectorVisible, and supports separate history vs constellation views", () => {
    useAppStore.getState().setActiveView("history");
    expect(useAppStore.getState().activeView).toBe("history");

    useAppStore.getState().setActiveView("constellation");
    expect(useAppStore.getState().activeView).toBe("constellation");

    useAppStore.getState().setLiveFollowEnabled(false);
    useAppStore.getState().setGraphScope("all");
    useAppStore.getState().setZoomOrbit("macro");
    useAppStore.getState().toggleInspectorVisible();
    useAppStore.getState().setActiveProjectRoot("D:\\development\\gCosmos");

    const saved = useAppStore.getState().settings;
    expect(saved.liveFollowEnabled).toBe(false);
    expect(saved.graphScope).toBe("all");
    expect(saved.zoomOrbit).toBe("macro");
    expect(saved.inspectorVisible).toBe(false);
    expect(saved.lastProjectRoot).toBe("D:\\development\\gCosmos");

    // Simulate hydrating on restart
    useAppStore.getState().hydrateSettings({
      ...DEFAULT_APP_SETTINGS,
      ...saved,
    });
    const hydrated = useAppStore.getState();
    expect(hydrated.liveFollowEnabled).toBe(false);
    expect(hydrated.graphScope).toBe("all");
    expect(hydrated.zoomOrbit).toBe("macro");
    expect(hydrated.inspectorVisible).toBe(false);
  });

  it("resets selectedCommitOid to new worktree HEAD and clears stale commitDetail when switching roots", () => {
    const commitA = {
      oid: "aaaa1111aaaa1111",
      shortOid: "aaaa111",
      parents: [],
      authorName: "Alice",
      authorEmail: "a@example.com",
      timestampEpoch: 100,
      summary: "Commit A",
      refs: ["main"],
    };
    const commitB = {
      oid: "bbbb2222bbbb2222",
      shortOid: "bbbb222",
      parents: [commitA.oid],
      authorName: "Bob",
      authorEmail: "b@example.com",
      timestampEpoch: 200,
      summary: "Commit B",
      refs: ["feature"],
    };

    useAppStore.setState({
      summary: { ...sampleSummary, rootPath: "D:\\repo\\main", headOid: commitA.oid },
      selectedCommitOid: commitA.oid,
      commitDetail: {
        commit: commitA,
        body: "",
        files: [{ path: "old-file.ts", status: "modified", additions: 5, deletions: 1 }],
      },
      commitFileDiff: {
        path: "old-file.ts",
        oldPath: null,
        isBinary: false,
        staged: false,
        additions: 5,
        deletions: 1,
        hunks: [],
        rawPatch: "",
      },
    });

    // Switch to a worktree whose graph includes commitA (ancestor) and HEAD=commitB
    useAppStore.getState().setObservatoryData(
      { ...sampleSummary, rootPath: "D:\\repo\\wt-feature", headOid: commitB.oid },
      {
        rows: [
          { commit: commitB, lane: 0, colorIndex: 0, edges: [] },
          { commit: commitA, lane: 0, colorIndex: 0, edges: [] },
        ],
        maxLanes: 1,
      },
      [],
      [],
      [],
      [],
      [],
      "none",
      [],
      []
    );

    const st = useAppStore.getState();
    expect(st.selectedCommitOid).toBe(commitB.oid);
    expect(st.commitDetail).toBeNull();
    expect(st.commitFileDiff).toBeNull();
  });
});
