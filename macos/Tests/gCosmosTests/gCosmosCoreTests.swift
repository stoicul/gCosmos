import Foundation
import Testing
@testable import gCosmosCore

@Suite("gCosmosCore Tests")
struct gCosmosCoreTests {
    private func makeTempRepo(name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gcosmos_mac_test_\(name)_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let runner = GitProcessRunner.shared
        _ = try runner.runGit(cwd: dir, args: ["init", "-b", "main"])
        _ = try runner.runGit(cwd: dir, args: ["config", "user.name", "macOS Tester"])
        _ = try runner.runGit(cwd: dir, args: ["config", "user.email", "mac@gcosmos.app"])
        return dir
    }

    private func commitNode(_ oid: String, parents: [String], refs: [String] = []) -> CommitNode {
        CommitNode(
            oid: oid,
            shortOid: String(oid.prefix(7)),
            parents: parents,
            authorName: "Tester",
            authorEmail: "test@example.com",
            timestampEpoch: 1_700_000_000,
            summary: "Commit \(oid)",
            refs: refs
        )
    }

    @Test("Graph layout linear and merge rails")
    func graphLayoutLinearAndMerge() {
        let empty = GraphLayoutEngine.layoutCommits([])
        #expect(empty.rows.isEmpty)
        #expect(empty.maxLanes == 0)

        let commits = [
            commitNode("c4", parents: ["c2", "c3"]),
            commitNode("c3", parents: ["c1"]),
            commitNode("c2", parents: ["c1"]),
            commitNode("c1", parents: []),
        ]
        let layout = GraphLayoutEngine.layoutCommits(commits)
        #expect(layout.maxLanes == 2)
        #expect(layout.rows[0].lane == 0)
        #expect(layout.rows[0].edges.count == 2)
        #expect(layout.rows[0].edges[0].isMerge == false)
        #expect(layout.rows[0].edges[1].isMerge == true)
        #expect(layout.rows[0].edges[1].toLane == 1)
        #expect(layout.rows[1].lane == 1)
        #expect(layout.rows[2].lane == 0)
    }

    @Test("Macro capsules collapse linear runs and preserve refs")
    func macroCapsulesCollapseLinearRuns() {
        let commits = [
            commitNode("c6", parents: ["c5"], refs: ["HEAD", "main"]),
            commitNode("c5", parents: ["c4"]),
            commitNode("c4", parents: ["c3"]),
            commitNode("c3", parents: ["c2"]),
            commitNode("c2", parents: ["c1"]),
            commitNode("c1", parents: []),
        ]
        let layout = GraphLayoutEngine.layoutCommits(commits)
        let capsules = GraphLayoutEngine.computeMacroCapsules(layout)
        #expect(capsules.count == 1)
        #expect(capsules[0].count == 4)
        #expect(capsules[0].startRow == 1)
        #expect(capsules[0].endRow == 4)
    }

    @Test("Unified diff parsing, word spans, and single hunk patch")
    func unifiedDiffParsingAndWordSpans() {
        let sample = """
        diff --git a/src/lib.rs b/src/lib.rs
        index 1111111..2222222 100644
        --- a/src/lib.rs
        +++ b/src/lib.rs
        @@ -1,4 +1,5 @@
         fn greet() {
        -    println!("hello");
        +    println!("hello cosmos");
        +    println!("extra");
         }
        @@ -20,2 +21,2 @@
        -let a = 1;
        +let a = 2;
        """
        let diff = DiffEngine.parseUnifiedDiff(path: "src/lib.rs", rawDiff: sample, staged: false)
        #expect(!diff.isBinary)
        #expect(diff.additions == 3)
        #expect(diff.deletions == 2)
        #expect(diff.hunks.count == 2)
        #expect(diff.hunks[0].lines[0].oldLineNo == 1)
        #expect(diff.hunks[1].lines[0].spans.contains(where: { $0.emphasized }))

        let hunkPatch = DiffEngine.buildHunkPatch(fileDiff: diff, hunkIndex: 1)
        #expect(hunkPatch != nil)
        #expect(hunkPatch?.contains("@@ -20,2 +21,2 @@") == true)
        #expect(hunkPatch?.contains("greet") == false)
    }

    @Test("Partial line selection patches forward and reverse and multi-file patch extraction")
    func partialLineSelectionAndPatchExtraction() {
        let raw = """
        --- a/file.txt
        +++ b/file.txt
        @@ -1,3 +1,5 @@
         keep1
        -old_line
        +new_line
        +extra_a
        +extra_b
         keep2
        """
        let diff = DiffEngine.parseUnifiedDiff(path: "file.txt", rawDiff: raw, staged: false)
        let forward = DiffEngine.buildLineSelectionPatch(fileDiff: diff, hunkIndex: 0, selectedIndices: [3], reverse: false)
        #expect(forward?.contains("@@ -1,3 +1,4 @@") == true)
        #expect(forward?.contains(" old_line") == true)
        #expect(forward?.contains("+extra_a") == true)
        #expect(forward?.contains("extra_b") == false)

        let reverse = DiffEngine.buildLineSelectionPatch(fileDiff: diff, hunkIndex: 0, selectedIndices: [3], reverse: true)
        #expect(reverse?.contains("@@ -1,4 +1,5 @@") == true)
        #expect(reverse?.contains(" new_line") == true)
        #expect(reverse?.contains("+extra_a") == true)
        #expect(reverse?.contains(" extra_b") == true)

        let multiPatch = """
        diff --git a/src/one.rs b/src/one.rs
        index 111..222 100644
        --- a/src/one.rs
        +++ b/src/one.rs
        @@ -1 +1 @@
        -old
        +new
        diff --git a/src/two.ts b/src/two.ts
        index 333..444 100644
        --- a/src/two.ts
        +++ b/src/two.ts
        @@ -1 +1 @@
        -const a = 1;
        +const a = 2;
        """
        let extracted = DiffEngine.extractFileDiffFromPatch(multiPatch: multiPatch, targetPath: "src/two.ts")
        #expect(extracted.contains("diff --git a/src/two.ts b/src/two.ts"))
        #expect(extracted.contains("+const a = 2;"))
        #expect(!extracted.contains("src/one.rs"))
    }

    @Test("Conflict parser 2-marker and diff3 with trivial whitespace detection")
    func conflictParserTwoMarkerAndDiff3() {
        let diff3 = """
        <<<<<<< HEAD
        let x  =  1;
        ||||||| base
        let x = 0;
        =======
        let x = 1;
        >>>>>>> feat/ws
        """
        #expect(ConflictParser.containsConflictMarkers(diff3))
        let segs = ConflictParser.parseConflictSegments(diff3)
        #expect(segs.count == 1)
        if case .conflict(_, _, let oursLabel, let theirsLabel, _, let base, _, let trivial) = segs[0] {
            #expect(oursLabel == "HEAD")
            #expect(theirsLabel == "feat/ws")
            #expect(base == "let x = 0;")
            #expect(trivial == "let x  =  1;")
        } else {
            Issue.record("Expected conflict segment")
        }
    }

    @Test("Per-project theme resolution and worktree inheritance")
    func themeResolutionAndWorktreeInheritance() {
        var settings = AppSettings()
        settings.theme = "gcosmos-obsidian"
        settings.projectAppearances["/users/dev/myrepo"] = ProjectAppearanceOverride(
            themeId: "dracula",
            accentColor: "#38bdf8",
            surfaceOpacity: 0.82,
            ambientEffect: .snowfall
        )

        let resolved = ThemeCatalog.resolveEffectiveAppearance(
            settings: settings,
            projectRoot: "/Users/dev/MyRepo/",
            activeWorktreePath: "/Users/dev/MyRepo-wt"
        )
        #expect(resolved.theme.id == "dracula")
        #expect(resolved.accentPrimary == "#38bdf8")
        #expect(abs(resolved.surfaceOpacity - 0.82) < 0.001)
        #expect(resolved.isWinter)
        #expect(resolved.hasProjectOverride)
    }

    @Test("Time Machine, Smart Lanes, Archaeology, Config & Doctor integration")
    func timeMachineSmartLanesArchaeologyConfigAndDoctor() throws {
        let dir = try makeTempRepo(name: "e2e")
        defer { try? FileManager.default.removeItem(at: dir) }
        let runner = GitProcessRunner.shared

        try "alpha\n".write(to: dir.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)
        try "beta\n".write(to: dir.appendingPathComponent("beta.txt"), atomically: true, encoding: .utf8)
        try "*.log\n".write(to: dir.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: dir, paths: ["alpha.txt", "beta.txt", ".gitignore"])
        _ = try runner.createCommit(repoURL: dir, summary: "initial commit", body: nil, amend: false)

        try "alpha v2\n".write(to: dir.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)
        try "secret local\n".write(to: dir.appendingPathComponent("beta.txt"), atomically: true, encoding: .utf8)
        _ = try SnapshotStore.assignFileToLane(repoURL: dir, laneId: "lane-a", filePath: "alpha.txt")
        _ = try SnapshotStore.assignFileToLane(repoURL: dir, laneId: "quarantine", filePath: "beta.txt")
        let laneRes = try SnapshotStore.commitLane(repoURL: dir, laneId: "lane-a", summary: "feat: commit alpha only", body: nil)
        #expect(laneRes.ok)

        let (wtAfterLane, _) = runner.readWorkingTreeStatus(repoURL: dir)
        #expect(wtAfterLane.map(\.path) == ["beta.txt"])

        let snap = try SnapshotStore.captureSnapshot(repoURL: dir, actionLabel: "Before wiping beta")
        // Time Machine snapshot refs must stay hidden from the main commit graph
        let (commitsAfterSnap, _) = runner.readCommits(repoURL: dir, limit: 20, scope: .all)
        #expect(!commitsAfterSnap.contains(where: { $0.summary.contains("gCosmos Time Machine") }))
        // Scoped readCommits works for .current and .local
        let (currentOnly, _) = runner.readCommits(repoURL: dir, limit: 20, scope: .current)
        let (localOnly, _) = runner.readCommits(repoURL: dir, limit: 20, scope: .local)
        #expect(!currentOnly.isEmpty)
        #expect(localOnly.count >= currentOnly.count)
        try "modified beta again\n".write(to: dir.appendingPathComponent("beta.txt"), atomically: true, encoding: .utf8)
        let restoreRes = try SnapshotStore.restoreSnapshot(repoURL: dir, snapshotId: snap.id)
        #expect(restoreRes.ok)
        let restoredBeta = try String(contentsOf: dir.appendingPathComponent("beta.txt"), encoding: .utf8)
        #expect(restoredBeta == "secret local\n")

        _ = try runner.discardFile(repoURL: dir, filePath: "beta.txt", isUntracked: false)

        let (ig, _) = try runner.debugGitignore(repoURL: dir, filePath: "debug.log")
        #expect(ig.ignored)
        #expect(ig.pattern == "*.log")

        let (hist, _) = try runner.fileHistory(repoURL: dir, filePath: "alpha.txt", limit: 10)
        #expect(hist.count == 2)
        let (oldSrc, _) = try runner.readFileAtCommit(repoURL: dir, oid: hist[1].oid, filePath: "alpha.txt")
        #expect(oldSrc == "alpha\n")

        let (blame, _) = try runner.blameFile(repoURL: dir, filePath: "alpha.txt")
        #expect(blame.count == 1)
        #expect(blame[0].content.contains("alpha v2"))

        let (hits, _) = try runner.pickaxeSearch(repoURL: dir, query: "alpha v2", isRegex: false)
        #expect(hits.count == 1)

        let (bloat, _) = try runner.analyzeRepoBloat(repoURL: dir, limit: 10)
        #expect(!bloat.isEmpty)

        _ = try runner.bisectStart(repoURL: dir, badRef: "HEAD", goodRef: hist[1].oid)
        let (bisectState, _) = try runner.getBisectState(repoURL: dir)
        #expect(bisectState.active)
        _ = try runner.bisectReset(repoURL: dir)
        let (bisectAfter, _) = try runner.getBisectState(repoURL: dir)
        #expect(!bisectAfter.active)

        let cfg = GitConfigSettings(scope: "local", userName: "macOS Dev", userEmail: "dev@gcosmos.app", pullRebase: "true")
        _ = try runner.writeGitConfigSettings(repoPath: dir.path, global: false, config: cfg)
        let (readBack, _) = try runner.readGitConfigSettings(repoPath: dir.path, global: false)
        #expect(readBack.userName == "macOS Dev")
        #expect(readBack.pullRebase == "true")

        let doctor = DoctorEngine.runDoctor(repoPath: dir.path)
        #expect(doctor.gitVersion != nil)
        #expect(doctor.checks.contains(where: { $0.id == "repo-health" }))
    }

    @Test("Block-Lego conflict resolution, dry-run merge-tree, visual rebase, and smart absorb")
    func conflictsRebaseAndSmartAbsorb() throws {
        let runner = GitProcessRunner.shared

        // 1. Conflict workflow & merge-tree dry-run
        let conflictDir = try makeTempRepo(name: "conflict")
        defer { try? FileManager.default.removeItem(at: conflictDir) }

        try "port=8080\n".write(to: conflictDir.appendingPathComponent("config.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: conflictDir, paths: ["config.txt"])
        _ = try runner.createCommit(repoURL: conflictDir, summary: "base config", body: nil, amend: false)

        _ = try runner.createBranch(repoURL: conflictDir, name: "feat/port", startPoint: nil, checkout: true)
        try "port=9000\n".write(to: conflictDir.appendingPathComponent("config.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: conflictDir, paths: ["config.txt"])
        _ = try runner.createCommit(repoURL: conflictDir, summary: "use port 9000", body: nil, amend: false)

        _ = try runner.checkoutBranch(repoURL: conflictDir, branchName: "main")
        try "port=7070\n".write(to: conflictDir.appendingPathComponent("config.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: conflictDir, paths: ["config.txt"])
        _ = try runner.createCommit(repoURL: conflictDir, summary: "use port 7070", body: nil, amend: false)

        let (dryRun, _) = try runner.dryRunMergeTree(repoURL: conflictDir, baseRef: "main", headRef: "feat/port")
        if case .conflicts(let paths, _) = dryRun.outcome {
            #expect(paths.contains("config.txt"))
        } else {
            Issue.record("Expected dry-run conflicts")
        }

        _ = try? runner.runGit(cwd: conflictDir, args: ["merge", "feat/port"])
        #expect(runner.detectActiveOperation(repoURL: conflictDir) == .merge)
        #expect(runner.listConflictedFiles(repoURL: conflictDir) == ["config.txt"])

        let (detail, _) = try runner.readConflictFileDetail(repoURL: conflictDir, filePath: "config.txt")
        #expect(detail.conflictCount == 1)
        #expect(detail.oursBlame != nil)
        #expect(detail.theirsBlame != nil)

        _ = try runner.saveResolvedConflict(repoURL: conflictDir, filePath: "config.txt", resolvedContent: "port=9090\n")
        _ = try runner.continueActiveOperation(repoURL: conflictDir)
        #expect(runner.detectActiveOperation(repoURL: conflictDir) == .none)

        // Leftover REBASE_HEAD without rebase-merge/ or rebase-apply/ must not falsely report .rebase
        let staleRebaseHead = conflictDir.appendingPathComponent(".git/REBASE_HEAD")
        try "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef\n".write(to: staleRebaseHead, atomically: true, encoding: .utf8)
        #expect(runner.detectActiveOperation(repoURL: conflictDir) == .none)
        try? FileManager.default.removeItem(at: staleRebaseHead)

        // 2. Visual Rebase (Reword + Fixup + Drop)
        let rebaseDir = try makeTempRepo(name: "rebase")
        defer { try? FileManager.default.removeItem(at: rebaseDir) }

        try "0\n".write(to: rebaseDir.appendingPathComponent("f.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: rebaseDir, paths: ["f.txt"])
        _ = try runner.createCommit(repoURL: rebaseDir, summary: "root", body: nil, amend: false)

        for (i, msg) in [(1, "first"), (2, "wip fix"), (3, "to drop")] {
            try "\(i)\n".write(to: rebaseDir.appendingPathComponent("f.txt"), atomically: true, encoding: .utf8)
            _ = try runner.stageFiles(repoURL: rebaseDir, paths: ["f.txt"])
            _ = try runner.createCommit(repoURL: rebaseDir, summary: msg, body: nil, amend: false)
        }

        var (plan, _) = try runner.listRebasePlan(repoURL: rebaseDir, ontoRef: "HEAD~3")
        #expect(plan.count == 3)
        plan[0].action = .reword
        plan[0].newMessage = "feat: clean first"
        plan[1].action = .fixup
        plan[2].action = .drop
        let rbRes = try runner.executeVisualRebase(repoURL: rebaseDir, ontoRef: "HEAD~3", items: plan)
        #expect(rbRes.ok)

        let logRes = try runner.runGit(cwd: rebaseDir, args: ["log", "--format=%s"])
        let messages = logRes.stdout.split(separator: "\n").map(String.init)
        #expect(messages == ["feat: clean first", "root"])

        // 3. Smart Hunk Absorb
        let absorbDir = try makeTempRepo(name: "absorb")
        defer { try? FileManager.default.removeItem(at: absorbDir) }
        try "a1\na2\n".write(to: absorbDir.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)
        try "b1\nb2\n".write(to: absorbDir.appendingPathComponent("beta.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: absorbDir, paths: ["alpha.txt", "beta.txt"])
        _ = try runner.createCommit(repoURL: absorbDir, summary: "base", body: nil, amend: false)

        _ = try runner.createBranch(repoURL: absorbDir, name: "feat/stack", startPoint: nil, checkout: true)
        try "a1_feat\na2\n".write(to: absorbDir.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: absorbDir, paths: ["alpha.txt"])
        _ = try runner.createCommit(repoURL: absorbDir, summary: "feat: alpha", body: nil, amend: false)

        try "b1_feat\nb2\n".write(to: absorbDir.appendingPathComponent("beta.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: absorbDir, paths: ["beta.txt"])
        _ = try runner.createCommit(repoURL: absorbDir, summary: "feat: beta", body: nil, amend: false)

        try "a1_feat_typo_fixed\na2\n".write(to: absorbDir.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)
        let (suggestions, _) = try runner.analyzeSmartAbsorb(repoURL: absorbDir, baseRef: "main")
        #expect(suggestions.count == 1)
        #expect(suggestions[0].targetSummary == "feat: alpha")
        let absRes = try runner.applyAbsorbFixups(repoURL: absorbDir, suggestions: suggestions)
        #expect(absRes.ok)

        let headMsg = try runner.runGit(cwd: absorbDir, args: ["log", "-1", "--format=%s"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(headMsg == "fixup! feat: alpha")
    }

    @Test("Worktree Orbit, Stacked Branches Cascade, and Image Diff")
    func worktreesStacksAndImageDiff() throws {
        let dir = try makeTempRepo(name: "orbit")
        let wtDir = dir.deletingLastPathComponent().appendingPathComponent("\(dir.lastPathComponent)-wt")
        defer {
            try? FileManager.default.removeItem(at: wtDir)
            try? FileManager.default.removeItem(at: dir)
        }
        let runner = GitProcessRunner.shared

        try Data("<svg></svg>\n".utf8).write(to: dir.appendingPathComponent("logo.svg"))
        _ = try runner.stageFiles(repoURL: dir, paths: ["logo.svg"])
        _ = try runner.createCommit(repoURL: dir, summary: "initial svg", body: nil, amend: false)

        try Data("<svg><circle/></svg>\n".utf8).write(to: dir.appendingPathComponent("logo.svg"))
        let img = runner.readImageDiffData(repoURL: dir, filePath: "logo.svg", staged: false)
        #expect(img.mimeType == "image/svg+xml")
        #expect(img.oldData != nil)
        #expect(img.newData != nil)
        #expect(img.oldData != img.newData)

        _ = try runner.discardFile(repoURL: dir, filePath: "logo.svg", isUntracked: false)

        _ = try runner.addWorktree(repoURL: dir, worktreePath: wtDir.path, branch: "feat/wt", createNew: true, startPoint: nil)
        let (wts, _) = try runner.listWorktrees(repoURL: dir)
        #expect(wts.count == 2)
        _ = try runner.removeWorktree(repoURL: dir, worktreePath: wtDir.path, force: true)

        // Stacked branches + Restack Cascade
        _ = try runner.createBranch(repoURL: dir, name: "feat/api", startPoint: nil, checkout: true)
        try "api v1\n".write(to: dir.appendingPathComponent("api.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: dir, paths: ["api.txt"])
        _ = try runner.createCommit(repoURL: dir, summary: "feat: api", body: nil, amend: false)
        _ = try runner.setStackParent(repoURL: dir, branch: "feat/api", parentBranch: "main")

        _ = try runner.createBranch(repoURL: dir, name: "feat/ui", startPoint: nil, checkout: true)
        try "ui v1\n".write(to: dir.appendingPathComponent("ui.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: dir, paths: ["ui.txt"])
        _ = try runner.createCommit(repoURL: dir, summary: "feat: ui", body: nil, amend: false)
        _ = try runner.setStackParent(repoURL: dir, branch: "feat/ui", parentBranch: "feat/api")

        _ = try runner.checkoutBranch(repoURL: dir, branchName: "feat/api")
        try "api v2\n".write(to: dir.appendingPathComponent("api2.txt"), atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: dir, paths: ["api2.txt"])
        _ = try runner.createCommit(repoURL: dir, summary: "feat: api v2", body: nil, amend: false)

        _ = try runner.restackCascade(repoURL: dir, rootBranch: "feat/api")
        _ = try runner.checkoutBranch(repoURL: dir, branchName: "feat/ui")
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("api2.txt").path))

        let (stacks, _) = try runner.detectBranchStacks(repoURL: dir)
        #expect(stacks.contains(where: { $0.name == "feat/ui" && $0.parentBranch == "feat/api" }))
    }

    @Test("Recursive multi-folder Spaces discovery and legacy AppSettings migration")
    func recursiveMultiFolderSpacesAndSettingsMigration() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("gcosmos_spaces_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }

        let personal = base.appendingPathComponent("personal")
        let work = base.appendingPathComponent("work")
        let topRepo = personal.appendingPathComponent("alpha")
        let nestedRepo = personal.appendingPathComponent("clients/acme/beta")
        let ignoredRepo = personal.appendingPathComponent("node_modules/fake-repo")
        let workRepo = work.appendingPathComponent("gamma")

        let runner = GitProcessRunner.shared
        for dir in [topRepo, nestedRepo, ignoredRepo, workRepo] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = try runner.runGit(cwd: dir, args: ["init", "-b", "main"])
        }

        let folders = [
            WorkspaceFolder(id: "sp-personal", name: "Personal", path: personal.path, maxDepth: 3),
            WorkspaceFolder(id: "sp-work", name: "Work", path: work.path, maxDepth: 2),
        ]
        let scanned = runner.scanWorkspaceFolders(folders)
        let personalNames = Set((scanned["sp-personal"] ?? []).map(\.repoName))
        let workNames = Set((scanned["sp-work"] ?? []).map(\.repoName))

        #expect(personalNames == ["alpha", "beta"])
        #expect(!personalNames.contains("fake-repo"))
        #expect(workNames == ["gamma"])

        // Legacy JSON without workspaceFolders migrates workspacePath automatically
        let legacyJson = """
        {
          "theme": "dracula",
          "surfaceOpacity": 0.75,
          "backdropEffect": "acrylic",
          "translucentChrome": true,
          "ambientEffect": "none",
          "ambientEffectIntensity": 0.5,
          "monoFontSize": 12,
          "workspacePath": "/tmp/legacy-ws",
          "commitLimit": 300,
          "autoLoadPrsAndWorktrees": true,
          "autoFetchMinutes": 0,
          "defaultPullRebase": false,
          "defaultDiffMode": "unified",
          "preferredTerminal": "tcosmos",
          "sidebarCollapsed": false,
          "projectAppearances": {}
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJson.utf8))
        #expect(decoded.theme == "dracula")
        #expect(decoded.workspaceFolders.count == 1)
        #expect(decoded.workspaceFolders[0].path == "/tmp/legacy-ws")
    }

    @Test("UpdateService SemVer parsing, tag filtering, and macOS ZIP asset selection")
    func updateServiceReleaseSelection() {
        #expect(SemVer(parsing: "v0.3.0") == SemVer(major: 0, minor: 3, patch: 0))
        #expect(SemVer(parsing: "macos-v0.4.1") == SemVer(major: 0, minor: 4, patch: 1))
        #expect(SemVer(parsing: "v0.3.0")! < SemVer(parsing: "macos-v0.4.0")!)

        // Release with only Windows executables must NOT match macOS even with higher version
        let windowsOnlyV31 = GitHubRelease(
            tagName: "v0.3.1",
            body: "Windows hotfix",
            htmlUrl: "https://example.com/v0.3.1",
            assets: [
                GitHubReleaseAsset(name: "gcosmos-desktop.exe", browserDownloadUrl: "https://example.com/gcosmos-desktop.exe", size: 12_000_000),
                GitHubReleaseAsset(name: "gCosmos_0.3.1_x64-setup.exe", browserDownloadUrl: "https://example.com/setup.exe", size: 15_000_000),
            ]
        )
        let windowsTaggedV5 = GitHubRelease(
            tagName: "windows-v0.5.0",
            body: "Windows release",
            htmlUrl: "https://example.com/win-0.5",
            assets: [
                GitHubReleaseAsset(name: "gCosmos-windows.zip", browserDownloadUrl: "https://example.com/win.zip", size: 10_000_000)
            ]
        )
        let macZipV4 = GitHubRelease(
            tagName: "v0.4.0",
            body: "macOS + Windows release",
            htmlUrl: "https://example.com/v0.4.0",
            assets: [
                GitHubReleaseAsset(name: "gcosmos-desktop.exe", browserDownloadUrl: "https://example.com/gcosmos-desktop.exe", size: 12_000_000),
                GitHubReleaseAsset(name: "gCosmos-macos-arm64.zip", browserDownloadUrl: "https://example.com/gCosmos-macos-arm64.zip", size: 18_000_000),
            ]
        )

        #expect(UpdateService.selectLatestUpdate(from: [windowsOnlyV31], currentVersion: "0.3.0") == nil)
        #expect(UpdateService.selectLatestUpdate(from: [windowsOnlyV31, windowsTaggedV5], currentVersion: "0.3.0") == nil)

        let selected = UpdateService.selectLatestUpdate(
            from: [windowsOnlyV31, windowsTaggedV5, macZipV4],
            currentVersion: "0.3.0"
        )
        #expect(selected?.version == "0.4.0")
        #expect(selected?.assetName == "gCosmos-macos-arm64.zip")
    }

    @Test("AppSettings resilient decoding preserves settings across cross-platform fields and restarts")
    func resilientSettingsPersistenceAcrossRestart() throws {
        // Cross-platform JSON written by Windows with "powershell" terminal and lowercase graphScope
        let crossPlatformJson = """
        {
          "theme": "tokyo-night",
          "accentColor": "#38bdf8",
          "surfaceOpacity": 0.77,
          "backdropEffect": "acrylic",
          "translucentChrome": true,
          "ambientEffect": "snowfall",
          "ambientEffectIntensity": 0.8,
          "monoFontSize": 14,
          "workspacePath": "/tmp/ws",
          "workspaceFolders": [{"id": "f1", "name": "Work", "path": "/tmp/ws", "maxDepth": 4, "isCollapsed": true}],
          "commitLimit": 500,
          "preferredTerminal": "powershell",
          "liveFollowEnabled": false,
          "graphScope": "all",
          "zoomOrbit": "macro",
          "inspectorVisible": false,
          "lastProjectRoot": "/tmp/ws/my-repo",
          "projectAppearances": {
            "/tmp/ws/my-repo": {
              "themeId": "dracula",
              "accentColor": "#bd93f9"
            }
          }
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(crossPlatformJson.utf8))
        #expect(decoded.theme == "tokyo-night")
        #expect(decoded.accentColor == "#38bdf8")
        #expect(abs(decoded.surfaceOpacity - 0.77) < 0.001)
        #expect(decoded.translucentChrome == true)
        #expect(decoded.preferredTerminal == .tcosmos) // safely fell back without wiping other settings!
        #expect(decoded.liveFollowEnabled == false)
        #expect(decoded.graphScope == .all)
        #expect(decoded.zoomOrbit == .macro)
        #expect(decoded.inspectorVisible == false)
        #expect(decoded.lastProjectRoot == "/tmp/ws/my-repo")
        #expect(decoded.workspaceFolders.first?.isCollapsed == true)
        #expect(decoded.projectAppearances["/tmp/ws/my-repo"]?.themeId == "dracula")

        // Round-trip through JSONEncoder/JSONDecoder
        let encoded = try JSONEncoder().encode(decoded)
        let roundTripped = try JSONEncoder().encode(try JSONDecoder().decode(AppSettings.self, from: encoded))
        let reDecoded = try JSONDecoder().decode(AppSettings.self, from: roundTripped)
        #expect(reDecoded == decoded)
    }

    @Test("Live probe filters deleted/prunable worktrees and detects edits across >30 dirty files")
    func liveProbeDeletedWorktreeAndManyChanges() throws {
        let repo = try makeTempRepo(name: "live_probe_edge")
        let wtPath = repo.deletingLastPathComponent().appendingPathComponent("wt_\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: repo)
            try? FileManager.default.removeItem(at: wtPath)
        }

        let runner = GitProcessRunner.shared
        try "init\n".write(to: repo.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        _ = try runner.stageAllSafe(repoURL: repo)
        _ = try runner.createCommit(repoURL: repo, summary: "init", body: nil, amend: false)

        // Add linked worktree and then delete it from disk without `git worktree prune`
        _ = try runner.addWorktree(repoURL: repo, worktreePath: wtPath.path, branch: "feat/deleted-wt", createNew: true, startPoint: nil)
        let beforeDelete = try runner.probeWorktreesActivity(repoURL: repo)
        #expect(beforeDelete.count == 2)

        try FileManager.default.removeItem(at: wtPath)
        let afterDelete = try runner.probeWorktreesActivity(repoURL: repo)
        #expect(afterDelete.count == 1)
        #expect(afterDelete.first?.isMain == true)

        // Deleted directory throws invalidRepository cleanly rather than running git in an inherited cwd
        var threwInvalid = false
        do {
            _ = try runner.readRepoSummary(repoURL: wtPath)
        } catch {
            threwInvalid = true
        }
        #expect(threwInvalid)

        // Create >30 untracked/dirty files including a filename with spaces, then touch file #35 into the future
        for idx in 0..<36 {
            let fname = idx == 35 ? "file with spaces 35.txt" : String(format: "file_%02d.txt", idx)
            try "v1\n".write(to: repo.appendingPathComponent(fname), atomically: true, encoding: .utf8)
        }
        let baseline = try runner.probeWorktreesActivity(repoURL: repo)
        #expect(baseline.first?.dirtyCount == 36)
        let baseEpoch = baseline.first?.lastActivityEpoch ?? 0

        let futureDate = Date().addingTimeInterval(60)
        try FileManager.default.setAttributes(
            [.modificationDate: futureDate],
            ofItemAtPath: repo.appendingPathComponent("file with spaces 35.txt").path
        )
        let afterEdit = try runner.probeWorktreesActivity(repoURL: repo)
        #expect((afterEdit.first?.lastActivityEpoch ?? 0) > baseEpoch)

        // Untracked directory path should not fail diffWorkingFile
        let dirURL = repo.appendingPathComponent("untracked_dir")
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let (dirDiff, _) = try runner.diffWorkingFile(repoURL: repo, filePath: "untracked_dir/", staged: false, isUntracked: true)
        #expect(dirDiff.hunks.isEmpty)

        // Full-context working tree diff should include unchanged surrounding lines
        let multi = (1...20).map { "line \($0)" }.joined(separator: "\n") + "\n"
        let multiURL = repo.appendingPathComponent("multi.txt")
        try multi.write(to: multiURL, atomically: true, encoding: .utf8)
        _ = try runner.stageFiles(repoURL: repo, paths: ["multi.txt"])
        _ = try runner.createCommit(repoURL: repo, summary: "add multi", body: nil, amend: false)

        let edited = (1...20).map { $0 == 10 ? "line 10 edited" : "line \($0)" }.joined(separator: "\n") + "\n"
        try edited.write(to: multiURL, atomically: true, encoding: .utf8)
        let (fullWorkingDiff, _) = try runner.diffWorkingFile(repoURL: repo, filePath: "multi.txt", staged: false, isUntracked: false, fullContext: true)
        #expect(fullWorkingDiff.hunks.count == 1)
        #expect((fullWorkingDiff.hunks.first?.lines.count ?? 0) >= 20)
    }

    @Test("WorkspaceFSEventsWatcher deduplicates nested roots and filters noisy build/object paths")
    func fseventsPathDeduplicationAndFiltering() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("gcosmos_fsevents_\(UUID().uuidString)", isDirectory: true)
        let sub = base.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let deduped = WorkspaceFSEventsWatcher.deduplicateRootPaths([
            sub.path,
            base.path,
            base.path + "/",
            base.appendingPathComponent("does_not_exist").path,
        ])
        #expect(deduped == [base.standardizedFileURL.path])

        #expect(WorkspaceFSEventsWatcher.shouldIgnoreEventPath("/Users/dev/app/node_modules/pkg/index.js") == true)
        #expect(WorkspaceFSEventsWatcher.shouldIgnoreEventPath("/Users/dev/app/.build/arm64-apple-macosx/debug") == true)
        #expect(WorkspaceFSEventsWatcher.shouldIgnoreEventPath("/Users/dev/app/.git/objects/ab/1234") == true)
        #expect(WorkspaceFSEventsWatcher.shouldIgnoreEventPath("/Users/dev/app/.git/logs/HEAD") == false)
        #expect(WorkspaceFSEventsWatcher.shouldIgnoreEventPath("/Users/dev/app/.git/HEAD") == false)
        #expect(WorkspaceFSEventsWatcher.shouldIgnoreEventPath("/Users/dev/app/Sources/Main.swift") == false)
    }
}
