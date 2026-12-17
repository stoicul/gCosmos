import Foundation

public enum SnapshotError: Error, LocalizedError, Sendable {
    case notFound(String)
    case invalidLane(String)
    case command(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let id): return "Snapshot not found: \(id)"
        case .invalidLane(let msg): return msg
        case .command(let msg): return msg
        }
    }
}

public enum SnapshotStore {
    private static let maxSnapshots = 100

    public static func resolveGcosmosDir(repoURL: URL) throws -> URL {
        let runner = GitProcessRunner.shared
        guard let gitDir = runner.resolveGitDir(repoURL: repoURL) else {
            throw SnapshotError.command("Unable to resolve .git directory for \(repoURL.path)")
        }
        let gcosmosDir = gitDir.appendingPathComponent("gcosmos")
        try FileManager.default.createDirectory(at: gcosmosDir, withIntermediateDirectories: true)
        return gcosmosDir
    }

    private static func uniqueTempIndex(in dir: URL, prefix: String) -> URL {
        dir.appendingPathComponent("\(prefix)-\(UUID().uuidString).idx")
    }

    // MARK: - Visual Time Machine

    public static func listSnapshots(repoURL: URL) throws -> [SnapshotEntry] {
        let dir = try resolveGcosmosDir(repoURL: repoURL)
        let logURL = dir.appendingPathComponent("time-machine.jsonl")
        guard FileManager.default.fileExists(atPath: logURL.path) else {
            return []
        }
        let text = try String(contentsOf: logURL, encoding: .utf8)
        let decoder = JSONDecoder()
        var entries: [SnapshotEntry] = text
            .split(separator: "\n")
            .compactMap { line in
                guard let data = String(line).data(using: .utf8) else { return nil }
                return try? decoder.decode(SnapshotEntry.self, from: data)
            }
        entries.reverse()
        return entries
    }

    @discardableResult
    public static func captureSnapshot(repoURL: URL, actionLabel: String) throws -> SnapshotEntry {
        let dir = try resolveGcosmosDir(repoURL: repoURL)
        let runner = GitProcessRunner.shared
        let nanos = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        let id = "snap-\(nanos)-\(Int.random(in: 100...999))"

        let headRef = (try? runner.runGit(cwd: repoURL, args: ["symbolic-ref", "--short", "HEAD"]))
            .flatMap { $0.succeeded ? $0.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil }
        let headOid = (try? runner.runGit(cwd: repoURL, args: ["rev-parse", "--verify", "HEAD"]))
            .flatMap { $0.succeeded ? $0.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil }
        let dirtyCount = (try? runner.runGit(cwd: repoURL, args: ["status", "--porcelain"]))
            .flatMap { $0.succeeded ? $0.stdout.split(separator: "\n").count : nil } ?? 0

        let tempIndex = uniqueTempIndex(in: dir, prefix: "tmp-tm")
        defer { try? FileManager.default.removeItem(at: tempIndex) }
        let env = ["GIT_INDEX_FILE": tempIndex.path]

        if let oid = headOid {
            _ = try? runner.runGit(cwd: repoURL, args: ["read-tree", oid], extraEnv: env)
        }
        _ = try? runner.runGit(cwd: repoURL, args: ["add", "-A"], extraEnv: env)

        var worktreeTreeOid: String?
        var snapshotRef: String?

        if let treeOut = try? runner.runGit(cwd: repoURL, args: ["write-tree"], extraEnv: env), treeOut.succeeded {
            let treeOid = treeOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !treeOid.isEmpty {
                worktreeTreeOid = treeOid
                var ctArgs = ["commit-tree", treeOid]
                if let parent = headOid {
                    ctArgs.append(contentsOf: ["-p", parent])
                }
                ctArgs.append(contentsOf: ["-m", "gCosmos Time Machine: \(actionLabel)"])
                if let ctOut = try? runner.runGit(cwd: repoURL, args: ctArgs), ctOut.succeeded {
                    let commitOid = ctOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    let refName = "refs/gcosmos/snapshots/\(id)"
                    if let refOut = try? runner.runGit(cwd: repoURL, args: ["update-ref", refName, commitOid]), refOut.succeeded {
                        snapshotRef = refName
                    }
                }
            }
        }

        let entry = SnapshotEntry(
            id: id,
            timestampUtc: ISO8601DateFormatter().string(from: Date()),
            actionLabel: actionLabel,
            headRef: headRef,
            headOid: headOid,
            worktreeTreeOid: worktreeTreeOid,
            snapshotRef: snapshotRef,
            dirtyCount: dirtyCount
        )

        var existing = (try? listSnapshots(repoURL: repoURL)) ?? []
        existing.reverse() // oldest first
        existing.append(entry)
        if existing.count > maxSnapshots {
            let dropN = existing.count - maxSnapshots
            for old in existing.prefix(dropN) {
                if let refName = old.snapshotRef {
                    _ = try? runner.runGit(cwd: repoURL, args: ["update-ref", "-d", refName])
                }
            }
            existing.removeFirst(dropN)
        }

        let encoder = JSONEncoder()
        let lines = existing.compactMap { item -> String? in
            guard let data = try? encoder.encode(item) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        let logURL = dir.appendingPathComponent("time-machine.jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: logURL, atomically: true, encoding: .utf8)

        return entry
    }

    public static func restoreSnapshot(repoURL: URL, snapshotId: String) throws -> MutationResult {
        let snapshots = try listSnapshots(repoURL: repoURL)
        guard let entry = snapshots.first(where: { $0.id == snapshotId }) else {
            throw SnapshotError.notFound(snapshotId)
        }

        _ = try? captureSnapshot(repoURL: repoURL, actionLabel: "Before restoring '\(entry.actionLabel)'")
        let runner = GitProcessRunner.shared
        var lastEvent: GitCommandEvent?

        if let oid = entry.headOid {
            let args = entry.headRef.map { ["checkout", "-B", $0, oid] } ?? ["checkout", "--detach", oid]
            let res = try runner.runGit(cwd: repoURL, args: args)
            guard res.succeeded else {
                throw SnapshotError.command(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            lastEvent = res.event
        }

        if let treeOid = entry.worktreeTreeOid {
            let rtRes = try runner.runGit(cwd: repoURL, args: ["read-tree", "--reset", "-u", treeOid])
            guard rtRes.succeeded else {
                throw SnapshotError.command(rtRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            lastEvent = rtRes.event
            if let oid = entry.headOid {
                _ = try? runner.runGit(cwd: repoURL, args: ["reset", "--mixed", oid])
            }
        }

        guard let ev = lastEvent else {
            throw SnapshotError.command("Snapshot contained no restorable HEAD or tree OID")
        }

        return MutationResult(
            ok: true,
            summary: "Restored Time Machine snapshot: \(entry.actionLabel)",
            commandEvent: ev
        )
    }

    // MARK: - Smart Staging Lanes & Quarantine

    private static func defaultLanes() -> [StagingLane] {
        [
            StagingLane(
                id: "lane-a",
                name: "Bucket A",
                kind: .bucket,
                color: "#FB923C"
            ),
            StagingLane(
                id: "quarantine",
                name: "Keep Local (Quarantine)",
                kind: .quarantine,
                color: "#FBBF24"
            ),
        ]
    }

    public static func loadLanes(repoURL: URL) throws -> [StagingLane] {
        let dir = try resolveGcosmosDir(repoURL: repoURL)
        let lanesURL = dir.appendingPathComponent("lanes.json")
        guard FileManager.default.fileExists(atPath: lanesURL.path) else {
            let defaults = defaultLanes()
            try saveLanes(repoURL: repoURL, lanes: defaults)
            return defaults
        }
        let data = try Data(contentsOf: lanesURL)
        var lanes = (try? JSONDecoder().decode([StagingLane].self, from: data)) ?? defaultLanes()
        if !lanes.contains(where: { $0.kind == .quarantine }) {
            lanes.append(defaultLanes()[1])
        }
        return lanes
    }

    public static func saveLanes(repoURL: URL, lanes: [StagingLane]) throws {
        let dir = try resolveGcosmosDir(repoURL: repoURL)
        let lanesURL = dir.appendingPathComponent("lanes.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(lanes)
        try data.write(to: lanesURL, options: .atomic)
    }

    public static func upsertLane(repoURL: URL, lane: StagingLane) throws -> [StagingLane] {
        var lanes = try loadLanes(repoURL: repoURL)
        if let idx = lanes.firstIndex(where: { $0.id == lane.id }) {
            lanes[idx] = lane
        } else {
            let pos = lanes.firstIndex(where: { $0.kind == .quarantine }) ?? lanes.count
            lanes.insert(lane, at: pos)
        }
        try saveLanes(repoURL: repoURL, lanes: lanes)
        return lanes
    }

    public static func deleteLane(repoURL: URL, laneId: String) throws -> [StagingLane] {
        var lanes = try loadLanes(repoURL: repoURL)
        if lanes.contains(where: { $0.id == laneId && $0.kind == .quarantine }) {
            throw SnapshotError.invalidLane("The Keep Local / Quarantine lane cannot be deleted")
        }
        lanes.removeAll { $0.id == laneId }
        try saveLanes(repoURL: repoURL, lanes: lanes)
        return lanes
    }

    public static func assignFileToLane(repoURL: URL, laneId: String?, filePath: String) throws -> [StagingLane] {
        var lanes = try loadLanes(repoURL: repoURL)
        for i in lanes.indices {
            lanes[i].files.removeAll { $0 == filePath }
        }
        if let targetId = laneId {
            guard let idx = lanes.firstIndex(where: { $0.id == targetId }) else {
                throw SnapshotError.invalidLane("Unknown lane: \(targetId)")
            }
            if !lanes[idx].files.contains(filePath) {
                lanes[idx].files.append(filePath)
            }
        }
        try saveLanes(repoURL: repoURL, lanes: lanes)
        return lanes
    }

    public static func quarantinedFiles(repoURL: URL) -> Set<String> {
        let lanes = (try? loadLanes(repoURL: repoURL)) ?? []
        return Set(lanes.filter { $0.kind == .quarantine }.flatMap(\.files))
    }

    public static func commitLane(
        repoURL: URL,
        laneId: String,
        summary: String,
        body: String?
    ) throws -> MutationResult {
        var lanes = try loadLanes(repoURL: repoURL)
        guard let laneIdx = lanes.firstIndex(where: { $0.id == laneId }) else {
            throw SnapshotError.invalidLane("Lane not found: \(laneId)")
        }
        if lanes[laneIdx].kind == .quarantine {
            throw SnapshotError.invalidLane("Quarantine lane files are shielded from committing")
        }
        if lanes[laneIdx].files.isEmpty {
            throw SnapshotError.invalidLane("Assign at least one file to this bucket before committing")
        }
        let summaryTrimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summaryTrimmed.isEmpty else {
            throw SnapshotError.invalidLane("Commit summary is required")
        }

        let laneName = lanes[laneIdx].name
        let laneFiles = lanes[laneIdx].files
        _ = try? captureSnapshot(repoURL: repoURL, actionLabel: "Before committing bucket '\(laneName)'")

        let dir = try resolveGcosmosDir(repoURL: repoURL)
        let tempIndex = uniqueTempIndex(in: dir, prefix: "tmp-lane")
        defer { try? FileManager.default.removeItem(at: tempIndex) }
        let env = ["GIT_INDEX_FILE": tempIndex.path]
        let runner = GitProcessRunner.shared

        if let headOut = try? runner.runGit(cwd: repoURL, args: ["rev-parse", "--verify", "HEAD"]), headOut.succeeded {
            let headOid = headOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let rtOut = try runner.runGit(cwd: repoURL, args: ["read-tree", headOid], extraEnv: env)
            if !rtOut.succeeded {
                throw SnapshotError.command(rtOut.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }

        let addOut = try runner.runGit(cwd: repoURL, args: ["add", "-A", "--"] + laneFiles, extraEnv: env)
        if !addOut.succeeded {
            throw SnapshotError.command(addOut.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let bodyTrimmed = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let message = bodyTrimmed.isEmpty ? "\(summaryTrimmed)\n" : "\(summaryTrimmed)\n\n\(bodyTrimmed)\n"
        let commitOut = try runner.runGit(
            cwd: repoURL,
            args: ["commit", "-F", "-"],
            extraEnv: env,
            stdinData: Data(message.utf8)
        )
        if !commitOut.succeeded {
            throw SnapshotError.command(commitOut.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        _ = try? runner.runGit(cwd: repoURL, args: ["reset", "--mixed", "HEAD", "--"] + laneFiles)

        lanes[laneIdx].files.removeAll()
        lanes[laneIdx].draftSummary = ""
        lanes[laneIdx].draftBody = ""
        try saveLanes(repoURL: repoURL, lanes: lanes)

        return MutationResult(
            ok: true,
            summary: "Committed \(laneFiles.count) file(s) from bucket '\(laneName)'",
            commandEvent: commitOut.event
        )
    }
}
