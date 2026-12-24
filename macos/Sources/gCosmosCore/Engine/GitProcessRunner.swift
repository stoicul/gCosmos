import Foundation

public enum GitCliError: Error, LocalizedError, Sendable {
    case spawn(program: String, message: String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case invalidRepository(String)

    public var errorDescription: String? {
        switch self {
        case .spawn(let program, let message):
            return "Failed to launch \(program): \(message)"
        case .commandFailed(let command, let exitCode, let stderr):
            let detail = stderr.isEmpty ? "exit code \(exitCode)" : stderr
            return "\(command) failed (\(exitCode)): \(detail)"
        case .invalidRepository(let path):
            return "Not a valid Git repository: \(path)"
        }
    }
}

public struct ProcessRunResult: Sendable {
    public let exitCode: Int32
    public let stdoutData: Data
    public let stderrData: Data
    public let durationMs: Int
    public let event: GitCommandEvent

    public var stdout: String { String(decoding: stdoutData, as: UTF8.self) }
    public var stderr: String { String(decoding: stderrData, as: UTF8.self) }
    public var succeeded: Bool { exitCode == 0 }
}

public final class GitProcessRunner: @unchecked Sendable {
    public static let shared = GitProcessRunner()

    private let commitEpochLock = NSLock()
    private var commitEpochCache: [String: Int64] = [:]

    private init() {}

    // MARK: - Low-Level Process Execution

    private static let baseEnvironment: [String: String] = {
        var env = ProcessInfo.processInfo.environment
        let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let prefixPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var parts = currentPath.split(separator: ":").map(String.init)
        for p in prefixPaths.reversed() where !parts.contains(p) {
            parts.insert(p, at: 0)
        }
        env["PATH"] = parts.joined(separator: ":")
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["LC_ALL"] = "C"
        return env
    }()

    private static let resolvedGitURL: URL? = {
        let fm = FileManager.default
        for candidate in ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"] {
            if fm.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate)
            }
        }
        return nil
    }()

    public static func enrichedEnvironment(extra: [String: String] = [:]) -> [String: String] {
        if extra.isEmpty { return baseEnvironment }
        var env = baseEnvironment
        for (k, v) in extra {
            env[k] = v
        }
        return env
    }

    public func runProgram(
        _ program: String,
        cwd: URL,
        args: [String],
        extraEnv: [String: String] = [:],
        stdinData: Data? = nil,
        timeoutSeconds: TimeInterval = 30
    ) throws -> ProcessRunResult {
        let start = Date()
        let process = Process()
        if program == "git", let gitURL = Self.resolvedGitURL {
            process.executableURL = gitURL
            process.arguments = args
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [program] + args
        }
        if FileManager.default.fileExists(atPath: cwd.path) {
            process.currentDirectoryURL = cwd
        }
        process.environment = Self.enrichedEnvironment(extra: extraEnv)

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        if let stdinData {
            let inPipe = Pipe()
            process.standardInput = inPipe
            inPipe.fileHandleForWriting.write(stdinData)
            try? inPipe.fileHandleForWriting.close()
        }

        do {
            try process.run()
        } catch {
            throw GitCliError.spawn(program: program, message: error.localizedDescription)
        }

        // Read stdout & stderr concurrently to avoid pipe buffer deadlocks.
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = DataBox()
        let errBox = DataBox()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let waitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            waitSem.signal()
        }

        let waitResult = waitSem.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            process.terminate()
            _ = waitSem.wait(timeout: .now() + 1.0)
        }
        _ = readGroup.wait(timeout: .now() + 2.0)

        let durationMs = max(0, Int(Date().timeIntervalSince(start) * 1000))
        let exitCode: Int32 = waitResult == .timedOut ? -2 : process.terminationStatus
        let outStr = String(decoding: outBox.data, as: UTF8.self)
        let errStr = waitResult == .timedOut
            ? "Command timed out after \(Int(timeoutSeconds))s"
            : String(decoding: errBox.data, as: UTF8.self)

        let event = GitCommandEvent(
            program: program,
            argsRedacted: args,
            cwd: cwd.path,
            durationMs: durationMs,
            exitCode: exitCode,
            stdoutPreview: String(outStr.trimmingCharacters(in: .whitespacesAndNewlines).prefix(260)),
            stderrPreview: String(errStr.trimmingCharacters(in: .whitespacesAndNewlines).prefix(260))
        )

        return ProcessRunResult(
            exitCode: exitCode,
            stdoutData: outBox.data,
            stderrData: waitResult == .timedOut ? Data(errStr.utf8) : errBox.data,
            durationMs: durationMs,
            event: event
        )
    }

    public func runGit(
        cwd: URL,
        args: [String],
        extraEnv: [String: String] = [:],
        stdinData: Data? = nil,
        timeoutSeconds: TimeInterval = 30
    ) throws -> ProcessRunResult {
        try runProgram("git", cwd: cwd, args: args, extraEnv: extraEnv, stdinData: stdinData, timeoutSeconds: timeoutSeconds)
    }

    private func ensureSuccess(_ res: ProcessRunResult, command: String, summary: String) throws -> MutationResult {
        if res.succeeded {
            return MutationResult(ok: true, summary: summary, commandEvent: res.event)
        }
        throw GitCliError.commandFailed(
            command: command,
            exitCode: res.exitCode,
            stderr: res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    // MARK: - Repository Reading & Scanning

    public func readRepoSummary(repoURL: URL, lightweight: Bool = false) throws -> RepoSummary {
        let fm = FileManager.default
        guard fm.fileExists(atPath: repoURL.path) else {
            throw GitCliError.invalidRepository(repoURL.path)
        }

        let rootPath: String
        let rootURL: URL
        let gitDirPath: String
        var usedFastDir = false

        if lightweight {
            let resolvedURL = repoURL.resolvingSymlinksInPath()
            var isGitDir: ObjCBool = false
            let candidateGit = resolvedURL.appendingPathComponent(".git")
            if fm.fileExists(atPath: candidateGit.path, isDirectory: &isGitDir), isGitDir.boolValue {
                rootURL = resolvedURL
                rootPath = resolvedURL.path
                gitDirPath = candidateGit.path
                usedFastDir = true
            } else {
                let topRes = try runGit(cwd: repoURL, args: ["rev-parse", "--show-toplevel"])
                guard topRes.succeeded else {
                    throw GitCliError.invalidRepository(repoURL.path)
                }
                rootPath = topRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                rootURL = URL(fileURLWithPath: rootPath)
                let gitDirRes = try runGit(cwd: rootURL, args: ["rev-parse", "--git-dir"])
                let rawGitDir = gitDirRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                gitDirPath = rawGitDir.hasPrefix("/") ? rawGitDir : rootURL.appendingPathComponent(rawGitDir).path
            }
        } else {
            let topRes = try runGit(cwd: repoURL, args: ["rev-parse", "--show-toplevel"])
            guard topRes.succeeded else {
                throw GitCliError.invalidRepository(repoURL.path)
            }
            rootPath = topRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            rootURL = URL(fileURLWithPath: rootPath)
            let gitDirRes = try runGit(cwd: rootURL, args: ["rev-parse", "--git-dir"])
            let rawGitDir = gitDirRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            gitDirPath = rawGitDir.hasPrefix("/") ? rawGitDir : rootURL.appendingPathComponent(rawGitDir).path
        }

        let gitDirURL = URL(fileURLWithPath: gitDirPath)
        let headRef: String?
        let headOid: String?
        let isDetached: Bool

        if usedFastDir, let direct = Self.readHeadDirect(gitDirURL: gitDirURL) {
            headRef = direct.headRef
            isDetached = direct.isDetached
            if let oid = direct.headOid {
                headOid = oid
            } else {
                let headOidRes = try? runGit(cwd: rootURL, args: ["rev-parse", "--verify", "HEAD"])
                headOid = (headOidRes?.succeeded == true)
                    ? headOidRes?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    : nil
            }
        } else {
            let headSym = try? runGit(cwd: rootURL, args: ["symbolic-ref", "--short", "HEAD"])
            headRef = (headSym?.succeeded == true)
                ? headSym?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            let headOidRes = try? runGit(cwd: rootURL, args: ["rev-parse", "--verify", "HEAD"])
            headOid = (headOidRes?.succeeded == true)
                ? headOidRes?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            isDetached = headRef == nil && headOid != nil
        }

        var localBranches: [BranchRef] = []
        var remoteBranches: [BranchRef] = []
        var tags: [TagRef] = []
        var remotes: [String] = []

        if !lightweight {
            if let refsRes = try? runGit(cwd: rootURL, args: [
                "for-each-ref",
                "--format=%(refname)\t%(refname:short)\t%(objectname)\t%(HEAD)\t%(committerdate:unix)",
                "refs/heads", "refs/remotes", "refs/tags",
            ]), refsRes.succeeded {
                for line in refsRes.stdout.split(separator: "\n") {
                    let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                    guard cols.count >= 4 else { continue }
                    let fullName = cols[0]
                    let shortName = cols[1]
                    let oid = cols[2]
                    let isHead = cols[3].trimmingCharacters(in: .whitespaces) == "*"
                    let commitEpoch: Int64 = cols.count >= 5 ? (Int64(cols[4].trimmingCharacters(in: .whitespaces)) ?? 0) : 0
                    if fullName.hasPrefix("refs/heads/") {
                        localBranches.append(BranchRef(name: shortName, fullName: fullName, targetOid: oid, isHead: isHead, isRemote: false, lastCommitEpoch: commitEpoch))
                    } else if fullName.hasPrefix("refs/remotes/") && !shortName.hasSuffix("/HEAD") {
                        remoteBranches.append(BranchRef(name: shortName, fullName: fullName, targetOid: oid, isHead: false, isRemote: true, lastCommitEpoch: commitEpoch))
                    } else if fullName.hasPrefix("refs/tags/") {
                        tags.append(TagRef(name: shortName, targetOid: oid))
                    }
                }
            }

            if let remRes = try? runGit(cwd: rootURL, args: ["remote"]), remRes.succeeded {
                remotes = remRes.stdout
                    .split(separator: "\n")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        }

        var dirtyCount = 0
        var untrackedCount = 0
        var dirtyPaths: [String] = []
        if let stRes = try? runGit(cwd: rootURL, args: ["status", "--porcelain=v1", "-z", "--untracked-files=normal"], timeoutSeconds: 8), stRes.succeeded {
            let parsed = Self.parsePorcelainZ(data: stRes.stdoutData)
            dirtyPaths = parsed.paths
            for item in parsed.items {
                if item.status == .untracked {
                    untrackedCount += 1
                } else {
                    dirtyCount += 1
                }
            }
        }

        let hasIndexLock = fm.fileExists(atPath: gitDirURL.appendingPathComponent("index.lock").path)

        var lastActivityEpoch = Self.computeWorktreeActivityEpoch(
            worktreeURL: rootURL,
            gitDirURL: gitDirURL,
            dirtyPaths: dirtyPaths,
            headCommitEpoch: nil
        )
        if !lightweight || isDetached {
            if let headLogRes = try? runGit(cwd: rootURL, args: ["log", "-1", "--format=%ct"]), headLogRes.succeeded,
               let headCommitEp = Int64(headLogRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)),
               headCommitEp > lastActivityEpoch
            {
                lastActivityEpoch = headCommitEp
            }
        }
        for b in localBranches where b.lastCommitEpoch > lastActivityEpoch {
            lastActivityEpoch = b.lastCommitEpoch
        }
        if lightweight,
           let newestRefRes = try? runGit(cwd: rootURL, args: [
               "for-each-ref", "--sort=-committerdate", "--count=1", "--format=%(committerdate:unix)", "refs/heads"
           ], timeoutSeconds: 2),
           newestRefRes.succeeded,
           let topBranchEp = Int64(newestRefRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)),
           topBranchEp > lastActivityEpoch
        {
            lastActivityEpoch = topBranchEp
        }

        // Also inspect linked worktree gitdirs under `.git/worktrees/*` so activity/edits in linked worktrees
        // (such as `.claude/worktrees/*`) surface the repository in Live Mode even when the main checkout is clean/older.
        let wtMetaRoot = gitDirURL.appendingPathComponent("worktrees")
        if let wtEntries = try? fm.contentsOfDirectory(
            at: wtMetaRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            let recentCutoffEp = Int64(Date().timeIntervalSince1970) - 48 * 3600
            for wtMeta in wtEntries.prefix(12) {
                for rel in ["logs/HEAD", "COMMIT_EDITMSG", "MERGE_HEAD", "rebase-merge", "rebase-apply", "CHERRY_PICK_HEAD"] {
                    if let attrs = try? fm.attributesOfItem(atPath: wtMeta.appendingPathComponent(rel).path),
                       let mod = attrs[.modificationDate] as? Date
                    {
                        let ep = Int64(mod.timeIntervalSince1970)
                        if ep > lastActivityEpoch { lastActivityEpoch = ep }
                    }
                }
                let idxMod = (try? fm.attributesOfItem(atPath: wtMeta.appendingPathComponent("index").path)[.modificationDate] as? Date)
                    .map { Int64($0.timeIntervalSince1970) } ?? 0
                let logsMod = (try? fm.attributesOfItem(atPath: wtMeta.appendingPathComponent("logs/HEAD").path)[.modificationDate] as? Date)
                    .map { Int64($0.timeIntervalSince1970) } ?? 0
                if max(idxMod, logsMod) >= recentCutoffEp,
                   let gitdirText = try? String(contentsOf: wtMeta.appendingPathComponent("gitdir"), encoding: .utf8)
                {
                    let dotGitURL = URL(fileURLWithPath: gitdirText.trimmingCharacters(in: .whitespacesAndNewlines))
                    let wtRootURL = dotGitURL.deletingLastPathComponent()
                    if fm.fileExists(atPath: wtRootURL.path),
                       let stRes = try? runGit(cwd: wtRootURL, args: ["status", "--porcelain=v1", "-z", "--untracked-files=normal"], timeoutSeconds: 4),
                       stRes.succeeded
                    {
                        let parsedWt = Self.parsePorcelainZ(data: stRes.stdoutData)
                        for item in parsedWt.items {
                            if item.status == .untracked {
                                untrackedCount += 1
                            } else {
                                dirtyCount += 1
                            }
                        }
                        let wtEp = Self.computeWorktreeActivityEpoch(
                            worktreeURL: wtRootURL,
                            gitDirURL: wtMeta,
                            dirtyPaths: parsedWt.paths,
                            headCommitEpoch: nil
                        )
                        if wtEp > lastActivityEpoch { lastActivityEpoch = wtEp }
                    }
                }
            }
        }

        return RepoSummary(
            rootPath: rootPath,
            gitDir: gitDirPath,
            repoName: URL(fileURLWithPath: rootPath).lastPathComponent,
            headRef: headRef,
            headOid: headOid,
            isDetached: isDetached,
            localBranches: localBranches,
            remoteBranches: remoteBranches,
            tags: tags,
            remotes: remotes,
            dirtyCount: dirtyCount,
            untrackedCount: untrackedCount,
            hasIndexLock: hasIndexLock,
            lastActivityEpoch: lastActivityEpoch
        )
    }

    private static let ignoredScanDirNames: Set<String> = [
        ".git", "node_modules", ".build", "target", "dist", "build", "DerivedData",
        "Pods", "vendor", ".venv", "venv", "__pycache__", ".cache", "Library", ".Trash",
        ".next", ".nuxt", ".turbo", "out", "coverage",
    ]

    public func scanWorkspaceRepos(rootPath: String, maxDepth: Int = 3) throws -> [RepoSummary] {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: rootPath)
        guard fm.fileExists(atPath: rootURL.path) else {
            throw GitCliError.invalidRepository("Folder does not exist: \(rootPath)")
        }

        let clampedDepth = max(1, min(6, maxDepth))
        var repoURLs: [URL] = []
        var seenDirs = Set<String>()

        func scanDir(_ dirURL: URL, depth: Int) {
            guard repoURLs.count < 120 else { return }

            var isGitDir: ObjCBool = false
            let dotGitPath = dirURL.appendingPathComponent(".git").path
            // Linked worktrees use a `.git` file; keep only primary repositories with `.git` directory.
            if fm.fileExists(atPath: dotGitPath, isDirectory: &isGitDir), isGitDir.boolValue {
                let norm = ThemeCatalog.normalizeProjectKey(dirURL.path)
                if seenDirs.insert(norm).inserted {
                    repoURLs.append(dirURL)
                }
                // Don't recurse inside a Git repository unless we are at root (depth == 0) with no other children.
                if depth > 0 { return }
            }

            guard depth < clampedDepth else { return }
            guard let contents = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }

            for item in contents {
                let name = item.lastPathComponent
                if Self.ignoredScanDirNames.contains(name) { continue }
                guard let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true,
                      values.isSymbolicLink != true else {
                    continue
                }
                scanDir(item, depth: depth + 1)
                if repoURLs.count >= 120 { return }
            }
        }

        scanDir(rootURL, depth: 0)

        var summaries: [RepoSummary?] = Array(repeating: nil, count: repoURLs.count)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        let lock = NSLock()
        for (idx, url) in repoURLs.enumerated() {
            queue.addOperation {
                if let summary = try? self.readRepoSummary(repoURL: url, lightweight: true) {
                    lock.lock()
                    summaries[idx] = summary
                    lock.unlock()
                }
            }
        }
        queue.waitUntilAllOperationsAreFinished()

        var repos: [RepoSummary] = []
        var seenPaths = Set<String>()
        for summary in summaries.compactMap({ $0 }) {
            let norm = ThemeCatalog.normalizeProjectKey(summary.rootPath)
            if seenPaths.insert(norm).inserted {
                repos.append(summary)
            }
        }
        return repos.sorted { $0.repoName.localizedCaseInsensitiveCompare($1.repoName) == .orderedAscending }
    }

    public func scanWorkspaceFolders(_ folders: [WorkspaceFolder]) -> [String: [RepoSummary]] {
        var result: [String: [RepoSummary]] = [:]
        for folder in folders {
            let found = (try? scanWorkspaceRepos(rootPath: folder.path, maxDepth: folder.maxDepth)) ?? []
            result[folder.id] = found
        }
        return result
    }

    public func readCommits(repoURL: URL, limit: Int = 300, scope: GraphScope = .all) -> ([CommitNode], GitCommandEvent) {
        let clamped = max(1, min(limit, 5000))
        var args = ["log"]
        switch scope {
        case .current:
            break
        case .local:
            args.append(contentsOf: ["--branches", "--tags"])
        case .all:
            args.append(contentsOf: ["--exclude=refs/gcosmos/*", "--all"])
        }
        args.append(contentsOf: ["--topo-order", "-n\(clamped)", "--decorate=short", "--format=%H\t%h\t%P\t%an\t%ae\t%at\t%D\t%s"])

        let res = (try? runGit(
            cwd: repoURL,
            args: args
        )) ?? ProcessRunResult(exitCode: -1, stdoutData: Data(), stderrData: Data(), durationMs: 0, event: GitCommandEvent(program: "git", argsRedacted: ["log"], cwd: repoURL.path, durationMs: 0, exitCode: -1, stdoutPreview: "", stderrPreview: ""))

        let commits: [CommitNode] = res.stdout
            .split(separator: "\n")
            .compactMap { line in
                let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard cols.count >= 8 else { return nil }
                let parents = cols[2].split(separator: " ").map(String.init).filter { !$0.isEmpty }
                let refs = cols[6]
                    .replacingOccurrences(of: "HEAD -> ", with: "HEAD, ")
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty && !$0.contains("gcosmos/snapshots/") }
                return CommitNode(
                    oid: cols[0],
                    shortOid: cols[1],
                    parents: parents,
                    authorName: cols[3],
                    authorEmail: cols[4],
                    timestampEpoch: Int64(cols[5]) ?? 0,
                    summary: cols[7],
                    refs: refs
                )
            }
        return (commits, res.event)
    }

    private static func parsePorcelainZ(data: Data) -> (items: [WorkingTreeFile], paths: [String]) {
        var items: [WorkingTreeFile] = []
        var paths: [String] = []
        var seenPaths = Set<String>()
        let chunks = data.split(separator: 0)
        var i = 0
        while i < chunks.count {
            let entry = String(decoding: chunks[i], as: UTF8.self)
            i += 1
            guard entry.count >= 4 else { continue }
            let chars = Array(entry)
            let x = chars[0]
            let y = chars[1]
            let path = String(chars[3...])

            // For renames/copies in -z mode, the next NUL-delimited record is the original path.
            if x == "R" || x == "C" || y == "R" || y == "C" {
                if i < chunks.count { i += 1 }
            }

            if seenPaths.insert(path).inserted {
                paths.append(path)
            }

            if x == "?" && y == "?" {
                items.append(WorkingTreeFile(path: path, status: .untracked, staged: false))
                continue
            }
            if x == "U" || y == "U" || (x == "A" && y == "A") || (x == "D" && y == "D") {
                items.append(WorkingTreeFile(path: path, status: .conflicted, staged: false))
                continue
            }
            if x != " " {
                items.append(WorkingTreeFile(path: path, status: mapStatusChar(x), staged: true))
            }
            if y != " " {
                items.append(WorkingTreeFile(path: path, status: mapStatusChar(y), staged: false))
            }
        }
        return (items, paths)
    }

    public func readWorkingTreeStatus(repoURL: URL) -> ([WorkingTreeFile], GitCommandEvent) {
        let res = (try? runGit(cwd: repoURL, args: ["status", "--porcelain=v1", "-z"]))
            ?? ProcessRunResult(exitCode: -1, stdoutData: Data(), stderrData: Data(), durationMs: 0, event: GitCommandEvent(program: "git", argsRedacted: ["status"], cwd: repoURL.path, durationMs: 0, exitCode: -1, stdoutPreview: "", stderrPreview: ""))

        let parsed = Self.parsePorcelainZ(data: res.stdoutData)
        return (parsed.items, res.event)
    }

    private static func mapStatusChar(_ ch: Character) -> FileStatusKind {
        switch ch {
        case "A": return .added
        case "D": return .deleted
        case "R": return .renamed
        case "U": return .conflicted
        case "?": return .untracked
        default: return .modified
        }
    }

    public func openRepoObservatory(repoURL: URL, commitLimit: Int = 300, scope: GraphScope = .all) throws -> RepoObservatoryPayload {
        let summary = try readRepoSummary(repoURL: repoURL)
        let rootURL = URL(fileURLWithPath: summary.rootPath)
        let (commits, logEv) = readCommits(repoURL: rootURL, limit: commitLimit, scope: scope)
        let layout = GraphLayoutEngine.layoutCommits(commits)
        let macroCapsules = GraphLayoutEngine.computeMacroCapsules(layout)
        let (workingTree, statusEv) = readWorkingTreeStatus(repoURL: rootURL)
        let stashes = (try? listStashes(repoURL: rootURL).0) ?? []
        let lanes = (try? SnapshotStore.loadLanes(repoURL: rootURL)) ?? []
        let snapshots = (try? SnapshotStore.listSnapshots(repoURL: rootURL)) ?? []
        let activeOperation = detectActiveOperation(repoURL: rootURL)
        let conflictedFiles = listConflictedFiles(repoURL: rootURL)

        return RepoObservatoryPayload(
            summary: summary,
            layout: layout,
            macroCapsules: macroCapsules,
            workingTree: workingTree,
            stashes: stashes,
            lanes: lanes,
            snapshots: snapshots,
            activeOperation: activeOperation,
            conflictedFiles: conflictedFiles,
            commandEvents: [statusEv, logEv]
        )
    }

    // MARK: - Diffs & Commit Details

    public func diffWorkingFile(repoURL: URL, filePath: String, staged: Bool, isUntracked: Bool, fullContext: Bool = false) throws -> (FileDiff, GitCommandEvent) {
        if isUntracked {
            let fullPath = repoURL.appendingPathComponent(filePath)
            var isDir: ObjCBool = false
            let fm = FileManager.default
            if !fm.fileExists(atPath: fullPath.path, isDirectory: &isDir) || isDir.boolValue {
                let empty = FileDiff(path: filePath, oldPath: nil, isBinary: false, staged: false, additions: 0, deletions: 0, hunks: [], rawPatch: "")
                let ev = GitCommandEvent(program: "fs", argsRedacted: ["read-untracked", filePath], cwd: repoURL.path, durationMs: 0, exitCode: 0, stdoutPreview: "Directory or missing", stderrPreview: "")
                return (empty, ev)
            }
            let maxBytes = 512 * 1024
            let fileSize = (try? fm.attributesOfItem(atPath: fullPath.path)[.size] as? NSNumber)?.intValue ?? 0
            let data: Data
            if fileSize > maxBytes, let handle = try? FileHandle(forReadingFrom: fullPath) {
                defer { try? handle.close() }
                data = handle.readData(ofLength: maxBytes)
            } else {
                data = (try? Data(contentsOf: fullPath)) ?? Data()
            }
            let diff = DiffEngine.synthesizeUntrackedFileDiff(path: filePath, data: data)
            let ev = GitCommandEvent(
                program: "fs",
                argsRedacted: ["read-untracked", filePath],
                cwd: repoURL.path,
                durationMs: 1,
                exitCode: 0,
                stdoutPreview: fileSize > maxBytes ? "Synthesized preview (\(diff.additions) lines, truncated from \(fileSize) bytes)" : "Synthesized \(diff.additions) lines",
                stderrPreview: ""
            )
            return (diff, ev)
        }

        var args = ["diff"]
        if staged { args.append("--cached") }
        args.append("--no-color")
        if fullContext { args.append("--unified=999999") }
        args.append(contentsOf: ["--", filePath])
        let res = try runGit(cwd: repoURL, args: args)
        var diff = DiffEngine.parseUnifiedDiff(path: filePath, rawDiff: res.stdout, staged: staged)
        if fullContext && diff.hunks.isEmpty && !diff.isBinary {
            let fullPath = repoURL.appendingPathComponent(filePath)
            let text: String? = staged
                ? (try? runGit(cwd: repoURL, args: ["show", ":\(filePath)"]))?.stdout
                : (try? String(contentsOf: fullPath, encoding: .utf8))
            if let text {
                let rawLines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                let trimmedLines = (rawLines.last == "" && rawLines.count > 1) ? Array(rawLines.dropLast()) : rawLines
                let lines = trimmedLines.enumerated().map { idx, content in
                    DiffLine(kind: .context, oldLineNo: idx + 1, newLineNo: idx + 1, content: content)
                }
                if !lines.isEmpty {
                    let hunk = DiffHunk(
                        index: 0,
                        header: "@@ -1,\(lines.count) +1,\(lines.count) @@",
                        oldStart: 1,
                        oldLines: lines.count,
                        newStart: 1,
                        newLines: lines.count,
                        lines: lines
                    )
                    diff = FileDiff(path: filePath, oldPath: diff.oldPath, isBinary: false, staged: staged, additions: 0, deletions: 0, hunks: [hunk], rawPatch: res.stdout)
                }
            }
        }
        return (diff, res.event)
    }

    public func readCommitDetail(repoURL: URL, oid: String) throws -> (CommitDetail, GitCommandEvent) {
        let fmt = "%H\t%h\t%P\t%an\t%ae\t%at\t%D\t%s\n--GCOSMOS-BODY--\n%b\n--GCOSMOS-NUMSTAT--"
        var res = try runGit(cwd: repoURL, args: ["show", "--numstat", "--format=\(fmt)", oid])
        guard res.succeeded else {
            throw GitCliError.commandFailed(command: "git show \(oid)", exitCode: res.exitCode, stderr: res.stderr)
        }

        func parseCommitShowOutput(_ stdout: String) -> (CommitNode, String, [CommitChangedFile]) {
            let partsBody = stdout.components(separatedBy: "\n--GCOSMOS-BODY--\n")
            let headerLine = partsBody.first ?? ""
            let restAfterBody = partsBody.count > 1 ? partsBody[1] : ""
            let partsNumstat = restAfterBody.components(separatedBy: "\n--GCOSMOS-NUMSTAT--")
            let body = (partsNumstat.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let numstatSection = partsNumstat.count > 1 ? partsNumstat[1] : ""

            let cols = headerLine.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            let node = CommitNode(
                oid: cols.count > 0 ? cols[0] : oid,
                shortOid: cols.count > 1 ? cols[1] : String(oid.prefix(7)),
                parents: cols.count > 2 ? cols[2].split(separator: " ").map(String.init) : [],
                authorName: cols.count > 3 ? cols[3] : "",
                authorEmail: cols.count > 4 ? cols[4] : "",
                timestampEpoch: cols.count > 5 ? (Int64(cols[5]) ?? 0) : 0,
                summary: cols.count > 7 ? cols[7] : "",
                refs: cols.count > 6
                    ? cols[6].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    : []
            )

            var files: [CommitChangedFile] = []
            for line in numstatSection.split(separator: "\n") {
                let ns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard ns.count >= 3 else { continue }
                let add = Int(ns[0]) ?? 0
                let del = Int(ns[1]) ?? 0
                let path = ns[2]
                files.append(CommitChangedFile(path: path, status: "M", additions: add, deletions: del))
            }
            return (node, body, files)
        }

        var (node, body, files) = parseCommitShowOutput(res.stdout)
        if files.isEmpty && node.parents.count > 1,
           let mergeRes = try? runGit(cwd: repoURL, args: ["show", "-m", "--first-parent", "--numstat", "--format=\(fmt)", oid]),
           mergeRes.succeeded {
            let parsedMerge = parseCommitShowOutput(mergeRes.stdout)
            if !parsedMerge.2.isEmpty {
                node = parsedMerge.0
                body = parsedMerge.1
                files = parsedMerge.2
                res = mergeRes
            }
        }

        return (CommitDetail(commit: node, body: body, files: files), res.event)
    }

    public func diffCommitFile(
        repoURL: URL,
        oid: String,
        filePath: String,
        fullContext: Bool = false
    ) throws -> (FileDiff, GitCommandEvent) {
        var args = ["show", "--no-color", "--format="]
        if fullContext {
            args.append("--unified=999999")
        }
        args.append(contentsOf: [oid, "--", filePath])

        var res = try runGit(cwd: repoURL, args: args)
        if fullContext && res.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            res = try runGit(
                cwd: repoURL,
                args: ["show", "-m", "--first-parent", "--no-color", "--format=", "--unified=999999", oid, "--", filePath]
            )
        }
        var diff = DiffEngine.parseUnifiedDiff(path: filePath, rawDiff: res.stdout, staged: false)
        if fullContext && diff.hunks.isEmpty && !diff.isBinary {
            if let blobRes = try? runGit(cwd: repoURL, args: ["show", "\(oid):\(filePath)"]),
               blobRes.succeeded {
                let rawLines = blobRes.stdout.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                let trimmedLines = (rawLines.last == "" && rawLines.count > 1) ? Array(rawLines.dropLast()) : rawLines
                let lines = trimmedLines.enumerated().map { idx, text in
                    DiffLine(kind: .context, oldLineNo: idx + 1, newLineNo: idx + 1, content: text)
                }
                if !lines.isEmpty {
                    let hunk = DiffHunk(
                        index: 0,
                        header: "@@ -1,\(lines.count) +1,\(lines.count) @@ (full file)",
                        oldStart: 1,
                        oldLines: lines.count,
                        newStart: 1,
                        newLines: lines.count,
                        lines: lines
                    )
                    diff = FileDiff(
                        path: filePath,
                        oldPath: diff.oldPath,
                        isBinary: false,
                        staged: false,
                        additions: 0,
                        deletions: 0,
                        hunks: [hunk],
                        rawPatch: res.stdout
                    )
                }
            }
        }
        return (diff, res.event)
    }

    /// Reads the cumulative net file changes on `HEAD` relative to its closest integration base branch
    /// (e.g. `origin/development` or `origin/main`), falling back to recent commits when already on the base branch.
    public func readBranchNetSummary(repoURL: URL) throws -> BranchNetSummary? {
        guard let headRes = try? runGit(cwd: repoURL, args: ["rev-parse", "--verify", "HEAD"]),
              headRes.succeeded else { return nil }
        let headOid = headRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !headOid.isEmpty else { return nil }

        let headRef = (try? runGit(cwd: repoURL, args: ["symbolic-ref", "--short", "HEAD"]))
            .flatMap { $0.succeeded ? $0.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil }

        var candidates: [String] = []
        if let originHead = try? runGit(cwd: repoURL, args: ["symbolic-ref", "--short", "refs/remotes/origin/HEAD"]),
           originHead.succeeded {
            let trimmed = originHead.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { candidates.append(trimmed) }
        }
        for c in ["origin/development", "origin/main", "origin/master", "origin/develop", "development", "main", "master", "develop"] {
            if !candidates.contains(c) {
                candidates.append(c)
            }
        }

        var bestBase: (ref: String, mb: String, count: Int)?
        for candidate in candidates {
            if let headRef, candidate == headRef || candidate == "refs/heads/\(headRef)" {
                continue
            }
            guard let exists = try? runGit(cwd: repoURL, args: ["rev-parse", "--verify", "--quiet", "\(candidate)^{commit}"]),
                  exists.succeeded,
                  let mbRes = try? runGit(cwd: repoURL, args: ["merge-base", candidate, headOid]),
                  mbRes.succeeded
            else { continue }

            let mb = mbRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !mb.isEmpty, mb != headOid else { continue }
            if let cntRes = try? runGit(cwd: repoURL, args: ["rev-list", "--count", "\(mb)..\(headOid)"]),
               cntRes.succeeded,
               let cnt = Int(cntRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)),
               cnt > 0
            {
                if bestBase == nil || cnt < bestBase!.count {
                    bestBase = (candidate, mb, cnt)
                }
            }
        }

        var baseRef = ""
        var baseOid = ""
        var commitCount = 0

        if let best = bestBase {
            baseRef = best.ref
            baseOid = best.mb
            commitCount = best.count
        } else if let recentRes = try? runGit(cwd: repoURL, args: ["rev-list", "--first-parent", "--since=48 hours ago", "-n", "15", headOid]),
                  recentRes.succeeded
        {
            let oids = recentRes.stdout.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if let oldest = oids.last,
               let parentRes = try? runGit(cwd: repoURL, args: ["rev-parse", "--verify", "--quiet", "\(oldest)^"]),
               parentRes.succeeded
            {
                baseOid = parentRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                commitCount = oids.count
                baseRef = oids.count == 1 ? "latest commit" : "recent (\(oids.count) commits)"
            }
        }

        if baseOid.isEmpty,
           let prevRes = try? runGit(cwd: repoURL, args: ["rev-parse", "--verify", "--quiet", "\(headOid)^"]),
           prevRes.succeeded
        {
            baseOid = prevRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            commitCount = 1
            baseRef = "HEAD~1"
        }

        guard !baseOid.isEmpty else { return nil }

        var statusByPath: [String: String] = [:]
        if let stRes = try? runGit(cwd: repoURL, args: ["diff", "--name-status", "--no-renames", baseOid, headOid]),
           stRes.succeeded {
            for line in stRes.stdout.split(separator: "\n") {
                let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard cols.count >= 2 else { continue }
                statusByPath[cols[1]] = String(cols[0].prefix(1)).uppercased()
            }
        }

        guard let numRes = try? runGit(cwd: repoURL, args: ["diff", "--numstat", "--no-renames", baseOid, headOid]),
              numRes.succeeded else { return nil }

        var files: [CommitChangedFile] = []
        var totalAdd = 0
        var totalDel = 0
        for line in numRes.stdout.split(separator: "\n") {
            let ns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard ns.count >= 3 else { continue }
            let add = Int(ns[0]) ?? 0
            let del = Int(ns[1]) ?? 0
            let path = ns[2]
            totalAdd += add
            totalDel += del
            files.append(CommitChangedFile(path: path, status: statusByPath[path] ?? "M", additions: add, deletions: del))
        }

        return BranchNetSummary(
            baseRef: baseRef,
            baseOid: baseOid,
            headOid: headOid,
            commitCount: commitCount,
            files: files,
            totalAdditions: totalAdd,
            totalDeletions: totalDel
        )
    }

    public func diffRangeFile(repoURL: URL, baseOid: String, headOid: String, filePath: String) throws -> (FileDiff, GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["diff", "--no-color", "-U4", baseOid, headOid, "--", filePath])
        let diff = DiffEngine.parseUnifiedDiff(path: filePath, rawDiff: res.stdout, staged: false)
        return (diff, res.event)
    }

    // MARK: - Staging, Patching & Commits

    public func stageFiles(repoURL: URL, paths: [String]) throws -> MutationResult {
        guard !paths.isEmpty else {
            throw GitCliError.commandFailed(command: "git add", exitCode: 1, stderr: "No files specified")
        }
        let res = try runGit(cwd: repoURL, args: ["add", "-A", "--"] + paths)
        return try ensureSuccess(res, command: "git add", summary: "Staged \(paths.count) file(s)")
    }

    public func unstageFiles(repoURL: URL, paths: [String]) throws -> MutationResult {
        guard !paths.isEmpty else {
            throw GitCliError.commandFailed(command: "git reset", exitCode: 1, stderr: "No files specified")
        }
        let res = try runGit(cwd: repoURL, args: ["reset", "HEAD", "--"] + paths)
        return try ensureSuccess(res, command: "git reset", summary: "Unstaged \(paths.count) file(s)")
    }

    public func stageAll(repoURL: URL) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["add", "-A"])
        return try ensureSuccess(res, command: "git add -A", summary: "Staged all changes")
    }

    public func stageAllSafe(repoURL: URL) throws -> MutationResult {
        let shielded = SnapshotStore.quarantinedFiles(repoURL: repoURL)
        if shielded.isEmpty {
            return try stageAll(repoURL: repoURL)
        }
        let (wt, _) = readWorkingTreeStatus(repoURL: repoURL)
        let toStage = wt.filter { !$0.staged && !shielded.contains($0.path) }.map(\.path)
        if toStage.isEmpty {
            throw GitCliError.commandFailed(
                command: "stage-all-safe",
                exitCode: 1,
                stderr: "No non-quarantined unstaged files to stage (\(shielded.count) shielded in Quarantine)"
            )
        }
        return try stageFiles(repoURL: repoURL, paths: toStage)
    }

    public func unstageAll(repoURL: URL) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["reset", "HEAD"])
        return try ensureSuccess(res, command: "git reset HEAD", summary: "Unstaged all changes")
    }

    public func discardFile(repoURL: URL, filePath: String, isUntracked: Bool) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before discarding \(filePath)")
        if isUntracked {
            let target = repoURL.appendingPathComponent(filePath)
            try? FileManager.default.removeItem(at: target)
            let ev = GitCommandEvent(program: "fs", argsRedacted: ["rm", filePath], cwd: repoURL.path, durationMs: 1, exitCode: 0, stdoutPreview: "Removed untracked file", stderrPreview: "")
            return MutationResult(ok: true, summary: "Discarded untracked \(filePath)", commandEvent: ev)
        }
        let res = try runGit(cwd: repoURL, args: ["checkout", "--", filePath])
        return try ensureSuccess(res, command: "git checkout --", summary: "Discarded changes in \(filePath)")
    }

    public func applyPatchToIndex(repoURL: URL, patch: String, reverse: Bool) throws -> MutationResult {
        var args = ["apply", "--cached", "--unidiff-zero"]
        if reverse { args.append("--reverse") }
        let res = try runGit(cwd: repoURL, args: args, stdinData: Data(patch.utf8))
        return try ensureSuccess(res, command: "git apply --cached", summary: reverse ? "Unstaged selection" : "Staged selection")
    }

    public func createCommit(repoURL: URL, summary: String, body: String?, amend: Bool) throws -> MutationResult {
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GitCliError.commandFailed(command: "git commit", exitCode: 1, stderr: "Commit summary cannot be empty")
        }
        let label = amend ? "Before amending '\(trimmed)'" : "Before commit '\(trimmed)'"
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: label)

        let bodyTrimmed = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fullMsg = bodyTrimmed.isEmpty ? "\(trimmed)\n" : "\(trimmed)\n\n\(bodyTrimmed)\n"
        var args = ["commit", "-F", "-"]
        if amend { args.insert("--amend", at: 1) }

        let res = try runGit(cwd: repoURL, args: args, stdinData: Data(fullMsg.utf8))
        return try ensureSuccess(res, command: "git commit", summary: amend ? "Amended commit: \(trimmed)" : "Committed: \(trimmed)")
    }

    // MARK: - Branches, Tags, Remotes, Stashes & Clone/Init

    public func checkoutBranch(repoURL: URL, branchName: String) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["checkout", branchName])
        return try ensureSuccess(res, command: "git checkout", summary: "Checked out \(branchName)")
    }

    public func createBranch(repoURL: URL, name: String, startPoint: String?, checkout: Bool) throws -> MutationResult {
        var args = checkout ? ["checkout", "-b", name] : ["branch", name]
        if let sp = startPoint?.trimmingCharacters(in: .whitespacesAndNewlines), !sp.isEmpty {
            args.append(sp)
        }
        let res = try runGit(cwd: repoURL, args: args)
        return try ensureSuccess(res, command: "create branch", summary: "Created branch \(name)")
    }

    public func deleteBranch(repoURL: URL, name: String, force: Bool) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before deleting branch \(name)")
        let res = try runGit(cwd: repoURL, args: ["branch", force ? "-D" : "-d", name])
        return try ensureSuccess(res, command: "git branch -d", summary: "Deleted branch \(name)")
    }

    public func mergeBranch(repoURL: URL, sourceRef: String) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before merging \(sourceRef)")
        let res = try runGit(cwd: repoURL, args: ["merge", sourceRef])
        return try ensureSuccess(res, command: "git merge", summary: "Merged \(sourceRef)")
    }

    public func cherryPickCommit(repoURL: URL, oid: String) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before cherry-pick \(oid.prefix(7))")
        let res = try runGit(cwd: repoURL, args: ["cherry-pick", oid])
        return try ensureSuccess(res, command: "git cherry-pick", summary: "Cherry-picked \(oid.prefix(7))")
    }

    public func revertCommit(repoURL: URL, oid: String) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before revert \(oid.prefix(7))")
        let res = try runGit(cwd: repoURL, args: ["revert", "--no-edit", oid])
        return try ensureSuccess(res, command: "git revert", summary: "Reverted \(oid.prefix(7))")
    }

    public func createTag(repoURL: URL, name: String, targetOid: String?, message: String?) throws -> MutationResult {
        var args = ["tag"]
        if let msg = message?.trimmingCharacters(in: .whitespacesAndNewlines), !msg.isEmpty {
            args.append(contentsOf: ["-a", name, "-m", msg])
        } else {
            args.append(name)
        }
        if let target = targetOid?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty {
            args.append(target)
        }
        let res = try runGit(cwd: repoURL, args: args)
        return try ensureSuccess(res, command: "git tag", summary: "Created tag \(name)")
    }

    public func deleteTag(repoURL: URL, name: String) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["tag", "-d", name])
        return try ensureSuccess(res, command: "git tag -d", summary: "Deleted tag \(name)")
    }

    public func fetchRemote(repoURL: URL, remote: String?) throws -> MutationResult {
        let args = remote.map { ["fetch", "--prune", $0] } ?? ["fetch", "--all", "--prune"]
        let res = try runGit(cwd: repoURL, args: args, timeoutSeconds: 45)
        return try ensureSuccess(res, command: "git fetch", summary: "Fetched remotes")
    }

    public func pullCurrent(repoURL: URL, rebase: Bool) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before pull")
        let args = rebase ? ["pull", "--rebase"] : ["pull"]
        let res = try runGit(cwd: repoURL, args: args, timeoutSeconds: 45)
        return try ensureSuccess(res, command: "git pull", summary: rebase ? "Pulled (--rebase)" : "Pulled")
    }

    public func pushCurrent(repoURL: URL, forceWithLease: Bool) throws -> MutationResult {
        let args = forceWithLease ? ["push", "--force-with-lease"] : ["push"]
        let res = try runGit(cwd: repoURL, args: args, timeoutSeconds: 45)
        return try ensureSuccess(res, command: "git push", summary: forceWithLease ? "Pushed (--force-with-lease)" : "Pushed")
    }

    public func listStashes(repoURL: URL) throws -> ([StashEntry], GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["stash", "list", "--format=%gd\t%H\t%gs"])
        guard res.succeeded else { return ([], res.event) }
        var list: [StashEntry] = []
        for (idx, line) in res.stdout.split(separator: "\n").enumerated() {
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard cols.count >= 3 else { continue }
            list.append(StashEntry(index: idx, reference: cols[0], message: cols[2], oid: cols[1]))
        }
        return (list, res.event)
    }

    public func createStash(repoURL: URL, message: String?, includeUntracked: Bool) throws -> MutationResult {
        var args = ["stash", "push"]
        if includeUntracked { args.append("-u") }
        if let msg = message?.trimmingCharacters(in: .whitespacesAndNewlines), !msg.isEmpty {
            args.append(contentsOf: ["-m", msg])
        }
        let res = try runGit(cwd: repoURL, args: args)
        return try ensureSuccess(res, command: "git stash push", summary: "Saved stash")
    }

    public func applyStash(repoURL: URL, stashRef: String, pop: Bool) throws -> MutationResult {
        if pop {
            _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before popping \(stashRef)")
        }
        let res = try runGit(cwd: repoURL, args: ["stash", pop ? "pop" : "apply", stashRef])
        return try ensureSuccess(res, command: "git stash", summary: pop ? "Popped \(stashRef)" : "Applied \(stashRef)")
    }

    public func dropStash(repoURL: URL, stashRef: String) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before dropping \(stashRef)")
        let res = try runGit(cwd: repoURL, args: ["stash", "drop", stashRef])
        return try ensureSuccess(res, command: "git stash drop", summary: "Dropped \(stashRef)")
    }

    public func cloneRepository(url: String, destination: String) throws -> MutationResult {
        let destURL = URL(fileURLWithPath: destination)
        let parent = destURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let res = try runGit(cwd: parent, args: ["clone", url, destination], timeoutSeconds: 120)
        return try ensureSuccess(res, command: "git clone", summary: "Cloned \(url)")
    }

    public func initRepository(path: String) throws -> MutationResult {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let res = try runGit(cwd: url, args: ["init", "-b", "main"])
        return try ensureSuccess(res, command: "git init", summary: "Initialized repository at \(path)")
    }

    // MARK: - Dry-Run Merge Tree

    public func dryRunMergeTree(repoURL: URL, baseRef: String, headRef: String) throws -> (DryRunPreview, GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["merge-tree", "--write-tree", "--name-only", baseRef, headRef])
        let outcome: DryRunOutcome
        if res.exitCode == 0 {
            let tree = res.stdout.split(separator: "\n").first.map(String.init) ?? ""
            outcome = .cleanMerge(treeOid: tree.trimmingCharacters(in: .whitespacesAndNewlines))
        } else if res.exitCode == 1 {
            let lines = res.stdout.split(separator: "\n").map(String.init)
            let files = lines.dropFirst().filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("CONFLICT") }
            let messages = lines.filter { $0.hasPrefix("CONFLICT") }
            outcome = .conflicts(conflictedPaths: files, messages: messages)
        } else {
            let err = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if err.contains("unknown option") || err.contains("unrecognized") {
                outcome = .unsupported(reason: err)
            } else {
                outcome = .error(message: err.isEmpty ? "merge-tree failed" : err)
            }
        }
        return (DryRunPreview(baseRef: baseRef, headRef: headRef, outcome: outcome, durationMs: res.durationMs), res.event)
    }

    // MARK: - Phase 4: Conflicts, Visual Rebase & Smart Absorb

    public func resolveGitDir(repoURL: URL) -> URL? {
        guard let res = try? runGit(cwd: repoURL, args: ["rev-parse", "--git-dir"]), res.succeeded else {
            return nil
        }
        let raw = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("/") {
            return URL(fileURLWithPath: raw)
        }
        return repoURL.appendingPathComponent(raw)
    }

    public func detectActiveOperation(repoURL: URL) -> ActiveOperation {
        guard let gitDir = resolveGitDir(repoURL: repoURL) else { return .none }
        let fm = FileManager.default
        // Match Git's own rebase state detection (`rebase-merge/` or `rebase-apply/`).
        // A leftover `REBASE_HEAD` file alone does not mean a rebase is in progress.
        if fm.fileExists(atPath: gitDir.appendingPathComponent("rebase-merge").path)
            || fm.fileExists(atPath: gitDir.appendingPathComponent("rebase-apply").path)
        {
            return .rebase
        }
        if fm.fileExists(atPath: gitDir.appendingPathComponent("MERGE_HEAD").path) { return .merge }
        if fm.fileExists(atPath: gitDir.appendingPathComponent("CHERRY_PICK_HEAD").path) { return .cherryPick }
        if fm.fileExists(atPath: gitDir.appendingPathComponent("REVERT_HEAD").path) { return .revert }
        return .none
    }

    public func listConflictedFiles(repoURL: URL) -> [String] {
        guard let res = try? runGit(cwd: repoURL, args: ["diff", "--name-only", "--diff-filter=U"]), res.succeeded else {
            return []
        }
        return res.stdout
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func readBlameHint(repoURL: URL, rev: String, filePath: String) -> ConflictBlameHint? {
        guard let res = try? runGit(cwd: repoURL, args: ["log", "-n", "1", "--format=%h\t%an\t%cr\t%s", rev, "--", filePath]),
              res.succeeded else {
            return nil
        }
        guard let first = res.stdout.split(separator: "\n").first else { return nil }
        let cols = first.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard cols.count >= 1, !cols[0].isEmpty else { return nil }
        return ConflictBlameHint(
            shortOid: cols[0],
            author: cols.count > 1 ? cols[1] : "",
            relativeTime: cols.count > 2 ? cols[2] : "",
            summary: cols.count > 3 ? cols[3] : ""
        )
    }

    private func trySynthesizeDiff3(repoURL: URL, filePath: String) -> String? {
        guard let base = try? runGit(cwd: repoURL, args: ["show", ":1:\(filePath)"]),
              let ours = try? runGit(cwd: repoURL, args: ["show", ":2:\(filePath)"]),
              let theirs = try? runGit(cwd: repoURL, args: ["show", ":3:\(filePath)"]),
              base.succeeded, ours.succeeded, theirs.succeeded else {
            return nil
        }

        let tmpDir = FileManager.default.temporaryDirectory
        let token = UUID().uuidString
        let pBase = tmpDir.appendingPathComponent("gcosmos_m_base_\(token).tmp")
        let pOurs = tmpDir.appendingPathComponent("gcosmos_m_ours_\(token).tmp")
        let pTheirs = tmpDir.appendingPathComponent("gcosmos_m_theirs_\(token).tmp")

        defer {
            try? FileManager.default.removeItem(at: pBase)
            try? FileManager.default.removeItem(at: pOurs)
            try? FileManager.default.removeItem(at: pTheirs)
        }

        do {
            try base.stdoutData.write(to: pBase)
            try ours.stdoutData.write(to: pOurs)
            try theirs.stdoutData.write(to: pTheirs)
            let merged = try runGit(cwd: repoURL, args: [
                "merge-file", "--diff3",
                "-L", "HEAD (Ours)",
                "-L", "Base (Ancestor)",
                "-L", "Incoming (Theirs)",
                "-p", pOurs.path, pBase.path, pTheirs.path,
            ])
            return merged.stdout
        } catch {
            return nil
        }
    }

    public func readConflictFileDetail(repoURL: URL, filePath: String) throws -> (ConflictFileDetail, GitCommandEvent) {
        let fullURL = repoURL.appendingPathComponent(filePath)
        let workingText = (try? String(contentsOf: fullURL, encoding: .utf8)) ?? ""
        let diff3Text = workingText.contains("|||||||") ? workingText : (trySynthesizeDiff3(repoURL: repoURL, filePath: filePath) ?? workingText)
        let segments = ConflictParser.parseConflictSegments(diff3Text)
        let conflictCount = segments.filter {
            if case .conflict = $0 { return true }
            return false
        }.count

        let oursBlame = readBlameHint(repoURL: repoURL, rev: "HEAD", filePath: filePath)
        let theirsRef = ["MERGE_HEAD", "REBASE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD"].first { ref in
            (try? runGit(cwd: repoURL, args: ["rev-parse", "--verify", ref]).succeeded) == true
        }
        let theirsBlame = theirsRef.flatMap { readBlameHint(repoURL: repoURL, rev: $0, filePath: filePath) }
        let res = try runGit(cwd: repoURL, args: ["diff", "--name-only", "--diff-filter=U"])

        return (
            ConflictFileDetail(
                path: filePath,
                segments: segments,
                conflictCount: conflictCount,
                oursBlame: oursBlame,
                theirsBlame: theirsBlame
            ),
            res.event
        )
    }

    public func saveResolvedConflict(repoURL: URL, filePath: String, resolvedContent: String) throws -> MutationResult {
        if ConflictParser.containsConflictMarkers(resolvedContent) {
            throw GitCliError.commandFailed(
                command: "resolve \(filePath)",
                exitCode: 1,
                stderr: "File still contains unresolved conflict markers (<<<<<<< / ======= / >>>>>>>). Resolve all blocks first."
            )
        }
        let target = repoURL.appendingPathComponent(filePath)
        try resolvedContent.write(to: target, atomically: true, encoding: .utf8)
        let res = try runGit(cwd: repoURL, args: ["add", "--", filePath])
        return try ensureSuccess(res, command: "git add \(filePath)", summary: "Marked \(filePath) resolved")
    }

    public func continueActiveOperation(repoURL: URL) throws -> MutationResult {
        switch detectActiveOperation(repoURL: repoURL) {
        case .merge:
            let res = try runGit(cwd: repoURL, args: ["commit", "--no-edit"])
            return try ensureSuccess(res, command: "git commit --no-edit", summary: "Completed merge")
        case .rebase:
            let res = try runGit(cwd: repoURL, args: ["rebase", "--continue"], extraEnv: ["GIT_EDITOR": "true"], stdinData: Data())
            return try ensureSuccess(res, command: "git rebase --continue", summary: "Continued rebase")
        case .cherryPick:
            let res = try runGit(cwd: repoURL, args: ["cherry-pick", "--continue"], extraEnv: ["GIT_EDITOR": "true"])
            return try ensureSuccess(res, command: "git cherry-pick --continue", summary: "Continued cherry-pick")
        case .revert:
            let res = try runGit(cwd: repoURL, args: ["revert", "--continue"], extraEnv: ["GIT_EDITOR": "true"])
            return try ensureSuccess(res, command: "git revert --continue", summary: "Continued revert")
        case .none:
            throw GitCliError.commandFailed(command: "continue", exitCode: 1, stderr: "No active merge, rebase, cherry-pick, or revert in progress.")
        }
    }

    public func abortActiveOperation(repoURL: URL) throws -> MutationResult {
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before aborting active operation")
        switch detectActiveOperation(repoURL: repoURL) {
        case .merge:
            let res = try runGit(cwd: repoURL, args: ["merge", "--abort"])
            return try ensureSuccess(res, command: "git merge --abort", summary: "Aborted merge")
        case .rebase:
            let res = try runGit(cwd: repoURL, args: ["rebase", "--abort"])
            return try ensureSuccess(res, command: "git rebase --abort", summary: "Aborted rebase")
        case .cherryPick:
            let res = try runGit(cwd: repoURL, args: ["cherry-pick", "--abort"])
            return try ensureSuccess(res, command: "git cherry-pick --abort", summary: "Aborted cherry-pick")
        case .revert:
            let res = try runGit(cwd: repoURL, args: ["revert", "--abort"])
            return try ensureSuccess(res, command: "git revert --abort", summary: "Aborted revert")
        case .none:
            throw GitCliError.commandFailed(command: "abort", exitCode: 1, stderr: "No active operation to abort.")
        }
    }

    public func listRebasePlan(repoURL: URL, ontoRef: String) throws -> ([RebasePlanItem], GitCommandEvent) {
        let range = "\(ontoRef)..HEAD"
        let res = try runGit(cwd: repoURL, args: ["log", "--reverse", "--format=%H\t%h\t%an\t%s", range])
        guard res.succeeded else {
            throw GitCliError.commandFailed(command: "git log \(range)", exitCode: res.exitCode, stderr: res.stderr)
        }
        let items: [RebasePlanItem] = res.stdout.split(separator: "\n").compactMap { line in
            let cols = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard cols.count >= 4 else { return nil }
            return RebasePlanItem(
                oid: cols[0],
                shortOid: cols[1],
                authorName: cols[2],
                summary: cols[3],
                action: .pick,
                newMessage: nil
            )
        }
        return (items, res.event)
    }

    public func executeVisualRebase(repoURL: URL, ontoRef: String, items: [RebasePlanItem]) throws -> MutationResult {
        let st = try runGit(cwd: repoURL, args: ["status", "--porcelain"])
        if !st.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw GitCliError.commandFailed(
                command: "visual-rebase",
                exitCode: 1,
                stderr: "Working tree has uncommitted changes. Commit, stash, or park them in a Smart Lane before rebasing."
            )
        }
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before Visual Rebase onto \(ontoRef)")

        let origBranchRes = try? runGit(cwd: repoURL, args: ["symbolic-ref", "--short", "HEAD"])
        let origBranch = (origBranchRes?.succeeded == true)
            ? origBranchRes?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            : nil

        let coRes = try runGit(cwd: repoURL, args: ["checkout", "--detach", ontoRef])
        guard coRes.succeeded else {
            return try ensureSuccess(coRes, command: "Detach onto rebase base", summary: "")
        }

        var lastEv = coRes.event
        var applied = 0
        var dropped = 0

        for item in items {
            switch item.action {
            case .drop:
                dropped += 1

            case .pick:
                let res = try runGit(cwd: repoURL, args: ["cherry-pick", item.oid])
                lastEv = res.event
                if !res.succeeded {
                    return try ensureSuccess(res, command: "Rebase pick \(item.shortOid)", summary: "")
                }
                applied += 1

            case .reword:
                let res = try runGit(cwd: repoURL, args: ["cherry-pick", item.oid])
                lastEv = res.event
                if !res.succeeded {
                    return try ensureSuccess(res, command: "Rebase reword \(item.shortOid)", summary: "")
                }
                let msg = item.newMessage?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? item.summary
                let amRes = try runGit(cwd: repoURL, args: ["commit", "--amend", "-F", "-"], stdinData: Data("\(msg)\n".utf8))
                lastEv = amRes.event
                if !amRes.succeeded {
                    return try ensureSuccess(amRes, command: "Reword commit message", summary: "")
                }
                applied += 1

            case .fixup:
                if applied == 0 {
                    let res = try runGit(cwd: repoURL, args: ["cherry-pick", item.oid])
                    lastEv = res.event
                    if !res.succeeded {
                        return try ensureSuccess(res, command: "Rebase pick first commit", summary: "")
                    }
                    applied += 1
                } else {
                    let res = try runGit(cwd: repoURL, args: ["cherry-pick", "--no-commit", item.oid])
                    lastEv = res.event
                    if !res.succeeded {
                        return try ensureSuccess(res, command: "Rebase fixup \(item.shortOid)", summary: "")
                    }
                    let amRes = try runGit(cwd: repoURL, args: ["commit", "--amend", "--no-edit"])
                    lastEv = amRes.event
                    if !amRes.succeeded {
                        return try ensureSuccess(amRes, command: "Amend fixup commit", summary: "")
                    }
                }

            case .squash:
                if applied == 0 {
                    let res = try runGit(cwd: repoURL, args: ["cherry-pick", item.oid])
                    lastEv = res.event
                    if !res.succeeded {
                        return try ensureSuccess(res, command: "Rebase pick first commit", summary: "")
                    }
                    applied += 1
                } else {
                    let prevMsg = (try? runGit(cwd: repoURL, args: ["log", "-1", "--format=%B"]))?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let res = try runGit(cwd: repoURL, args: ["cherry-pick", "--no-commit", item.oid])
                    lastEv = res.event
                    if !res.succeeded {
                        return try ensureSuccess(res, command: "Rebase squash \(item.shortOid)", summary: "")
                    }
                    let extra = item.newMessage?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? item.summary
                    let combined = "\(prevMsg)\n\n\(extra)\n"
                    let amRes = try runGit(cwd: repoURL, args: ["commit", "--amend", "-F", "-"], stdinData: Data(combined.utf8))
                    lastEv = amRes.event
                    if !amRes.succeeded {
                        return try ensureSuccess(amRes, command: "Amend squashed commit", summary: "")
                    }
                }
            }
        }

        if let branch = origBranch, !branch.isEmpty {
            let bRes = try runGit(cwd: repoURL, args: ["checkout", "-B", branch, "HEAD"])
            lastEv = bRes.event
            if !bRes.succeeded {
                return try ensureSuccess(bRes, command: "Update branch \(branch)", summary: "")
            }
        }

        return MutationResult(
            ok: true,
            summary: "Visual Rebase complete: \(applied) resulting commit(s), \(dropped) dropped",
            commandEvent: lastEv
        )
    }

    public func analyzeSmartAbsorb(repoURL: URL, baseRef: String) throws -> ([AbsorbSuggestion], GitCommandEvent) {
        let range = "\(baseRef)..HEAD"
        let logRes = try runGit(cwd: repoURL, args: ["log", "-n", "50", "--format=%H\t%h\t%s", range])
        var candidates: [String: (String, String)] = [:]
        if logRes.succeeded {
            for line in logRes.stdout.split(separator: "\n") {
                let cols = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                if cols.count >= 3 {
                    candidates[cols[0]] = (cols[1], cols[2])
                }
            }
        }
        guard !candidates.isEmpty else {
            return ([], logRes.event)
        }

        let filesRes = try runGit(cwd: repoURL, args: ["diff", "--name-only"])
        var suggestions: [AbsorbSuggestion] = []

        for filePath in filesRes.stdout.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty }) {
            guard let (fileDiff, _) = try? diffWorkingFile(repoURL: repoURL, filePath: filePath, staged: false, isUntracked: false) else {
                continue
            }
            for hunk in fileDiff.hunks where hunk.oldLines > 0 {
                let removedNos = hunk.lines.filter { $0.kind == .removed }.compactMap(\.oldLineNo)
                let start = removedNos.min() ?? max(1, hunk.oldStart)
                let end = removedNos.max() ?? max(1, hunk.oldStart)
                guard let blameRes = try? runGit(cwd: repoURL, args: ["blame", "--porcelain", "-L", "\(start),\(end)", "HEAD", "--", filePath]),
                      blameRes.succeeded else {
                    continue
                }
                var owners = Set<String>()
                for line in blameRes.stdout.split(separator: "\n") {
                    if let tok = line.split(whereSeparator: \.isWhitespace).first, tok.count == 40,
                       tok.allSatisfy(\.isHexDigit) {
                        owners.insert(String(tok))
                    }
                }
                if owners.count == 1, let ownerOid = owners.first, let (shortOid, summary) = candidates[ownerOid] {
                    suggestions.append(AbsorbSuggestion(
                        filePath: filePath,
                        hunkIndex: hunk.index,
                        hunkHeader: hunk.header,
                        targetOid: ownerOid,
                        targetShortOid: shortOid,
                        targetSummary: summary
                    ))
                }
            }
        }
        return (suggestions, filesRes.event)
    }

    public func applyAbsorbFixups(repoURL: URL, suggestions: [AbsorbSuggestion]) throws -> MutationResult {
        guard !suggestions.isEmpty else {
            throw GitCliError.commandFailed(command: "absorb", exitCode: 1, stderr: "No absorbable hunks provided.")
        }
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before Smart Hunk Absorb")

        var byTarget: [String: [AbsorbSuggestion]] = [:]
        for s in suggestions {
            byTarget[s.targetOid, default: []].append(s)
        }

        var cachedDiffs: [String: FileDiff] = [:]
        for s in suggestions where cachedDiffs[s.filePath] == nil {
            let (diff, _) = try diffWorkingFile(repoURL: repoURL, filePath: s.filePath, staged: false, isUntracked: false)
            cachedDiffs[s.filePath] = diff
        }

        var created = 0
        var lastEv: GitCommandEvent?
        for targetOid in byTarget.keys.sorted() {
            let group = byTarget[targetOid] ?? []
            guard let targetSummary = group.first?.targetSummary else { continue }
            for item in group {
                if let diff = cachedDiffs[item.filePath],
                   let patch = DiffEngine.buildHunkPatch(fileDiff: diff, hunkIndex: item.hunkIndex) {
                    _ = try applyPatchToIndex(repoURL: repoURL, patch: patch, reverse: false)
                }
            }
            let msg = "fixup! \(targetSummary)\n"
            let res = try runGit(cwd: repoURL, args: ["commit", "-F", "-"], stdinData: Data(msg.utf8))
            lastEv = res.event
            if !res.succeeded {
                return try ensureSuccess(res, command: "Create absorb fixup commit", summary: "")
            }
            created += 1
        }

        return MutationResult(
            ok: true,
            summary: "Created \(created) absorb fixup! commit(s)",
            commandEvent: lastEv ?? GitCommandEvent(program: "git", argsRedacted: ["commit"], cwd: repoURL.path, durationMs: 0, exitCode: 0, stdoutPreview: "", stderrPreview: "")
        )
    }

    // MARK: - Phase 5: Worktree Orbit, Stacks, Submodules, LFS, Image Diff & External Apps

    public func listWorktrees(repoURL: URL) throws -> ([WorktreeInfo], GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["worktree", "list", "--porcelain"])
        guard res.succeeded else {
            throw GitCliError.commandFailed(command: "git worktree list", exitCode: res.exitCode, stderr: res.stderr)
        }
        var items: [WorktreeInfo] = []
        var curPath: String?
        var curHead = ""
        var curBranch: String?
        var curDetached = false
        var curPrunable = false

        func flush() {
            if let p = curPath {
                items.append(WorktreeInfo(
                    path: p,
                    headOid: curHead,
                    branch: curBranch,
                    isMain: items.isEmpty,
                    isDetached: curDetached,
                    isPrunable: curPrunable
                ))
                curPath = nil
                curHead = ""
                curBranch = nil
                curDetached = false
                curPrunable = false
            }
        }

        for rawLine in res.stdout.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("worktree ") {
                curPath = String(line.dropFirst("worktree ".count))
            } else if line.hasPrefix("HEAD ") {
                curHead = String(line.dropFirst("HEAD ".count))
            } else if line.hasPrefix("branch ") {
                curBranch = String(line.dropFirst("branch ".count)).replacingOccurrences(of: "refs/heads/", with: "")
            } else if line == "detached" {
                curDetached = true
            } else if line.hasPrefix("prunable") {
                curPrunable = true
            }
        }
        flush()
        return (items, res.event)
    }

    /// Lightweight live-activity probe for all worktrees of a repository.
    /// Reads real commit timestamps, git operation state (`logs/HEAD`, merge/rebase), and dirty file mtimes
    /// (ignoring bare `.git/index` / `.git/HEAD` stat noise) so gCosmos can dynamically highlight and follow
    /// whichever worktree is actively being modified. Prunable/deleted worktrees are filtered out.
    public func probeWorktreesActivity(repoURL: URL) throws -> [WorktreeInfo] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: repoURL.path) else { return [] }
        let (baseWts, _) = try listWorktrees(repoURL: repoURL)

        return baseWts.prefix(20).compactMap { wt in
            guard !wt.isPrunable, fm.fileExists(atPath: wt.path) else {
                return nil
            }
            let wtURL = URL(fileURLWithPath: wt.path)
            var dirtyPaths: [String] = []
            var dirtyCount = 0
            if let st = try? runGit(cwd: wtURL, args: ["status", "--porcelain=v1", "-z", "--untracked-files=normal"], timeoutSeconds: 12),
               st.succeeded
            {
                let parsed = Self.parsePorcelainZ(data: st.stdoutData)
                dirtyPaths = parsed.paths
                dirtyCount = parsed.paths.count
            } else if !fm.fileExists(atPath: wt.path) {
                return nil
            }

            var headCommitEp: Int64?
            if !wt.headOid.isEmpty {
                commitEpochLock.lock()
                let cachedEp = commitEpochCache[wt.headOid]
                commitEpochLock.unlock()

                if let cachedEp {
                    headCommitEp = cachedEp
                } else if let logRes = try? runGit(cwd: wtURL, args: ["log", "-1", "--format=%ct", wt.headOid], timeoutSeconds: 3),
                          logRes.succeeded,
                          let ep = Int64(logRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
                {
                    headCommitEp = ep
                    commitEpochLock.lock()
                    if commitEpochCache.count > 2048 {
                        commitEpochCache.removeAll(keepingCapacity: true)
                    }
                    commitEpochCache[wt.headOid] = ep
                    commitEpochLock.unlock()
                }
            }

            let newestEpoch = Self.computeWorktreeActivityEpoch(
                worktreeURL: wtURL,
                gitDirURL: fastResolveGitDir(worktreeURL: wtURL),
                dirtyPaths: dirtyPaths,
                headCommitEpoch: headCommitEp
            )

            return WorktreeInfo(
                path: wt.path,
                headOid: wt.headOid,
                branch: wt.branch,
                isMain: wt.isMain,
                isDetached: wt.isDetached,
                isPrunable: wt.isPrunable,
                dirtyCount: dirtyCount,
                lastActivityEpoch: newestEpoch
            )
        }
    }

    private static func computeWorktreeActivityEpoch(
        worktreeURL: URL,
        gitDirURL: URL?,
        dirtyPaths: [String],
        headCommitEpoch: Int64?
    ) -> Int64 {
        let fm = FileManager.default
        var newest: Int64 = headCommitEpoch ?? 0

        if let gitDirURL {
            // Skip bare `index` and `HEAD`: IDEs, fsmonitor, and branch switches update them without code edits.
            for rel in ["logs/HEAD", "MERGE_HEAD", "rebase-merge", "rebase-apply", "CHERRY_PICK_HEAD"] {
                let target = gitDirURL.appendingPathComponent(rel)
                if let attrs = try? fm.attributesOfItem(atPath: target.path),
                   let mod = attrs[.modificationDate] as? Date
                {
                    let ep = Int64(mod.timeIntervalSince1970)
                    if ep > newest { newest = ep }
                }
            }
        }

        // Check actual modification times of dirty working-tree files so uncommitted live edits register accurately
        // even when many files (>25) are modified.
        for relPath in dirtyPaths.prefix(500) {
            let cleanRel = relPath.hasSuffix("/") ? String(relPath.dropLast()) : relPath
            let fileURL = worktreeURL.appendingPathComponent(cleanRel)
            if let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
               let mod = attrs[.modificationDate] as? Date
            {
                let ep = Int64(mod.timeIntervalSince1970)
                if ep > newest { newest = ep }
            }
            if relPath.hasSuffix("/"),
               let children = try? fm.contentsOfDirectory(at: fileURL, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
            {
                for child in children.prefix(20) {
                    if let mod = (try? child.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                        let ep = Int64(mod.timeIntervalSince1970)
                        if ep > newest { newest = ep }
                    }
                }
            }
        }

        return newest
    }

    private static func readHeadDirect(gitDirURL: URL) -> (headRef: String?, headOid: String?, isDetached: Bool)? {
        let headURL = gitDirURL.appendingPathComponent("HEAD")
        guard let raw = try? String(contentsOf: headURL, encoding: .utf8) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("ref:") {
            let fullRef = trimmed.dropFirst(4).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fullRef.isEmpty else { return nil }
            let shortRef = fullRef.hasPrefix("refs/heads/")
                ? String(fullRef.dropFirst("refs/heads/".count))
                : fullRef
            let looseRefURL = gitDirURL.appendingPathComponent(fullRef)
            var oid: String?
            if let refRaw = try? String(contentsOf: looseRefURL, encoding: .utf8) {
                let candidate = refRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.count >= 40 && candidate.allSatisfy(\.isHexDigit) {
                    oid = candidate
                }
            }
            return (shortRef, oid, false)
        }

        if trimmed.count >= 40 && trimmed.allSatisfy(\.isHexDigit) {
            return (nil, trimmed, true)
        }
        return nil
    }

    private func fastResolveGitDir(worktreeURL: URL) -> URL? {
        let dotGit = worktreeURL.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDir) else {
            return nil
        }
        if isDir.boolValue {
            return dotGit
        }
        guard let raw = try? String(contentsOf: dotGit, encoding: .utf8) else {
            return nil
        }
        for line in raw.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("gitdir:") {
                let p = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
                if p.hasPrefix("/") {
                    return URL(fileURLWithPath: p)
                }
                return worktreeURL.appendingPathComponent(p).standardizedFileURL
            }
        }
        return nil
    }

    public func addWorktree(repoURL: URL, worktreePath: String, branch: String, createNew: Bool, startPoint: String?) throws -> MutationResult {
        var args = ["worktree", "add"]
        if createNew {
            args.append(contentsOf: ["-b", branch, worktreePath])
            if let sp = startPoint?.trimmingCharacters(in: .whitespacesAndNewlines), !sp.isEmpty {
                args.append(sp)
            }
        } else {
            args.append(contentsOf: [worktreePath, branch])
        }
        let res = try runGit(cwd: repoURL, args: args)
        return try ensureSuccess(res, command: "git worktree add", summary: "Added worktree at \(worktreePath)")
    }

    public func removeWorktree(repoURL: URL, worktreePath: String, force: Bool) throws -> MutationResult {
        let args = force ? ["worktree", "remove", "--force", worktreePath] : ["worktree", "remove", worktreePath]
        let res = try runGit(cwd: repoURL, args: args)
        return try ensureSuccess(res, command: "git worktree remove", summary: "Removed worktree \(worktreePath)")
    }

    public func pruneWorktrees(repoURL: URL) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["worktree", "prune"])
        return try ensureSuccess(res, command: "git worktree prune", summary: "Pruned stale worktrees")
    }

    public func readGitConfigValue(cwd: URL, key: String, scopeFlag: String? = nil) -> String? {
        var args = ["config"]
        if let scopeFlag { args.append(scopeFlag) }
        args.append(contentsOf: ["--get", key])
        guard let res = try? runGit(cwd: cwd, args: args), res.succeeded else { return nil }
        let val = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return val.isEmpty ? nil : val
    }

    public func setStackParent(repoURL: URL, branch: String, parentBranch: String?) throws -> MutationResult {
        let key = "branch.\(branch).gcosmos-parent"
        if let parent = parentBranch?.trimmingCharacters(in: .whitespacesAndNewlines), !parent.isEmpty {
            let res = try runGit(cwd: repoURL, args: ["config", "--local", key, parent])
            return try ensureSuccess(res, command: "git config", summary: "Linked \(branch) -> parent \(parent)")
        } else {
            let res = try runGit(cwd: repoURL, args: ["config", "--local", "--unset", key])
            return try ensureSuccess(res, command: "git config --unset", summary: "Cleared stack parent for \(branch)")
        }
    }

    public func detectBranchStacks(repoURL: URL) throws -> ([StackBranchNode], GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["for-each-ref", "--format=%(refname:short)\t%(HEAD)", "refs/heads"])
        guard res.succeeded else { return ([], res.event) }

        var branches: [(String, Bool)] = []
        for line in res.stdout.split(separator: "\n") {
            let cols = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let name = cols.first?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
            let isHead = (cols.count > 1 ? cols[1].trimmingCharacters(in: .whitespaces) : "") == "*"
            branches.append((name, isHead))
        }

        let trunk = branches.first(where: { $0.0 == "main" || $0.0 == "master" })?.0
        var nodes: [StackBranchNode] = []
        for (name, isHead) in branches {
            let configured = readGitConfigValue(cwd: repoURL, key: "branch.\(name).gcosmos-parent")
            let parent = configured ?? (trunk != name ? trunk : nil)
            let ahead: Int
            if let p = parent,
               let cnt = try? runGit(cwd: repoURL, args: ["rev-list", "--count", "\(p)..\(name)"]),
               cnt.succeeded {
                ahead = Int(cnt.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            } else {
                ahead = 0
            }
            nodes.append(StackBranchNode(name: name, parentBranch: parent, aheadOfParent: ahead, isHead: isHead))
        }
        return (nodes, res.event)
    }

    public func restackCascade(repoURL: URL, rootBranch: String) throws -> MutationResult {
        let st = try runGit(cwd: repoURL, args: ["status", "--porcelain"])
        if !st.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw GitCliError.commandFailed(
                command: "restack-cascade",
                exitCode: 1,
                stderr: "Working tree has uncommitted changes. Commit or stash before restacking."
            )
        }
        _ = try? SnapshotStore.captureSnapshot(repoURL: repoURL, actionLabel: "Before Restack Cascade from \(rootBranch)")

        let (nodes, ev) = try detectBranchStacks(repoURL: repoURL)
        var byParent: [String: [String]] = [:]
        for n in nodes {
            if let p = n.parentBranch {
                byParent[p, default: []].append(n.name)
            }
        }

        let origBranch = (try? runGit(cwd: repoURL, args: ["symbolic-ref", "--short", "HEAD"]))?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)

        var queue = [rootBranch]
        var visited = Set<String>()
        var rebasedCount = 0
        var lastEv = ev

        while !queue.isEmpty {
            let parent = queue.removeFirst()
            if !visited.insert(parent).inserted { continue }
            for child in byParent[parent] ?? [] {
                let rb = try runGit(cwd: repoURL, args: ["rebase", parent, child])
                lastEv = rb.event
                if !rb.succeeded {
                    return try ensureSuccess(rb, command: "Restack \(child) onto \(parent)", summary: "")
                }
                rebasedCount += 1
                queue.append(child)
            }
        }

        if let orig = origBranch, !orig.isEmpty {
            _ = try? runGit(cwd: repoURL, args: ["checkout", orig])
        }

        return MutationResult(
            ok: true,
            summary: "Restack cascade complete (\(rebasedCount) child branch(es) updated)",
            commandEvent: lastEv
        )
    }

    public func listSubmodules(repoURL: URL) throws -> ([SubmoduleInfo], GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["submodule", "status"])
        guard res.succeeded else { return ([], res.event) }
        let items: [SubmoduleInfo] = res.stdout.split(separator: "\n").compactMap { rawLine in
            let line = String(rawLine)
            guard let prefix = line.first else { return nil }
            let status: String
            switch prefix {
            case "-": status = "uninitialized"
            case "+": status = "modified"
            case "U": status = "conflict"
            default: status = "clean"
            }
            let rest = line.dropFirst().trimmingCharacters(in: .whitespaces)
            let parts = rest.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 2 else { return nil }
            let oid = parts[0]
            let path = parts[1]
            let describe = parts.dropFirst(2).joined(separator: " ")
            return SubmoduleInfo(path: path, oid: oid, status: status, describe: describe)
        }
        return (items, res.event)
    }

    public func updateSubmodules(repoURL: URL, initSubmodules: Bool, recursive: Bool) throws -> MutationResult {
        var args = ["submodule", "update"]
        if initSubmodules { args.append("--init") }
        if recursive { args.append("--recursive") }
        let res = try runGit(cwd: repoURL, args: args, timeoutSeconds: 60)
        return try ensureSuccess(res, command: "git submodule update", summary: "Updated submodules")
    }

    public func inspectLfs(repoURL: URL) throws -> (LfsStatusInfo, GitCommandEvent) {
        guard let verRes = try? runGit(cwd: repoURL, args: ["lfs", "version"], timeoutSeconds: 3),
              verRes.succeeded else {
            let v = try runGit(cwd: repoURL, args: ["--version"])
            return (LfsStatusInfo(installed: false, version: nil, trackedPatterns: [], trackedFilesCount: 0), v.event)
        }
        let version = verRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let trackRes = try runGit(cwd: repoURL, args: ["lfs", "track"])
        let patterns = trackRes.stdout.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Listing tracked") }
        let filesCount = (try? runGit(cwd: repoURL, args: ["lfs", "ls-files", "-n"]))?.stdout
            .split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .count ?? 0
        return (LfsStatusInfo(installed: true, version: version, trackedPatterns: patterns, trackedFilesCount: filesCount), trackRes.event)
    }

    public func lfsPull(repoURL: URL) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["lfs", "pull"], timeoutSeconds: 120)
        return try ensureSuccess(res, command: "git lfs pull", summary: "Pulled Git LFS objects")
    }

    public static func isImagePath(_ path: String) -> Bool {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "gif", "webp", "bmp", "ico", "tiff"].contains(ext)
    }

    public func readImageDiffData(repoURL: URL, filePath: String, staged: Bool) -> ImageDiffData {
        let ext = URL(fileURLWithPath: filePath).pathExtension.lowercased()
        let mime: String
        switch ext {
        case "png": mime = "image/png"
        case "jpg", "jpeg": mime = "image/jpeg"
        case "gif": mime = "image/gif"
        case "webp": mime = "image/webp"
        case "svg": mime = "image/svg+xml"
        case "bmp": mime = "image/bmp"
        case "ico": mime = "image/x-icon"
        default: mime = "application/octet-stream"
        }

        let oldData: Data? = (try? runGit(cwd: repoURL, args: ["show", "HEAD:\(filePath)"]))
            .flatMap { $0.succeeded && !$0.stdoutData.isEmpty ? $0.stdoutData : nil }
        let newData: Data?
        if staged {
            newData = (try? runGit(cwd: repoURL, args: ["show", ":\(filePath)"]))
                .flatMap { $0.succeeded && !$0.stdoutData.isEmpty ? $0.stdoutData : nil }
        } else {
            newData = try? Data(contentsOf: repoURL.appendingPathComponent(filePath))
        }
        return ImageDiffData(path: filePath, mimeType: mime, oldData: oldData, newData: newData)
    }

    public func openExternalApp(target: String, mode: String) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        switch mode {
        case "url":
            guard target.hasPrefix("https://") || target.hasPrefix("http://") else {
                throw GitCliError.commandFailed(command: "open url", exitCode: 1, stderr: "Only http(s) URLs are allowed")
            }
            p.arguments = [target]
            try p.run()
            return "Opened \(target) in browser"

        case "finder", "explorer":
            p.arguments = [target]
            try p.run()
            return "Opened \(target) in Finder"

        case "iterm2":
            if FileManager.default.fileExists(atPath: "/Applications/iTerm.app") {
                p.arguments = ["-a", "iTerm", target]
                try p.run()
                return "Opened iTerm2 at \(target)"
            }
            p.arguments = ["-a", "Terminal", target]
            try p.run()
            return "Opened Terminal.app at \(target)"

        case "tcosmos":
            let appPaths = [
                "/Applications/tCosmos.app",
                "\(FileManager.default.homeDirectoryForCurrentUser.path)/Applications/tCosmos.app",
            ]
            if let tcosmosApp = appPaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
                p.arguments = ["-a", tcosmosApp, target]
                try p.run()
                return "Launched tCosmos at \(target)"
            }
            p.arguments = ["-a", "Terminal", target]
            try p.run()
            return "Opened Terminal.app at \(target)"

        default:
            p.arguments = ["-a", "Terminal", target]
            try p.run()
            return "Opened Terminal.app at \(target)"
        }
    }

    // MARK: - Phase 6: Bisect, Archaeology, PRs, Batch Fetch & Git Config

    public func getBisectState(repoURL: URL) throws -> (BisectState, GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["bisect", "log"])
        guard res.succeeded else {
            return (BisectState(active: false, currentOid: nil, logLines: []), res.event)
        }
        let currentOid = (try? runGit(cwd: repoURL, args: ["rev-parse", "--short", "HEAD"]))
            .flatMap { $0.succeeded ? $0.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil }
        let lines = res.stdout.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (BisectState(active: true, currentOid: currentOid, logLines: lines), res.event)
    }

    public func bisectStart(repoURL: URL, badRef: String, goodRef: String) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["bisect", "start", badRef, goodRef])
        return try ensureSuccess(res, command: "git bisect start", summary: "Started git bisect")
    }

    public func bisectMark(repoURL: URL, verdict: String) throws -> MutationResult {
        guard ["good", "bad", "skip"].contains(verdict) else {
            throw GitCliError.commandFailed(command: "git bisect \(verdict)", exitCode: 1, stderr: "Expected good, bad, or skip")
        }
        let res = try runGit(cwd: repoURL, args: ["bisect", verdict])
        return try ensureSuccess(res, command: "git bisect \(verdict)", summary: "Marked bisect commit \(verdict)")
    }

    public func bisectReset(repoURL: URL) throws -> MutationResult {
        let res = try runGit(cwd: repoURL, args: ["bisect", "reset"])
        return try ensureSuccess(res, command: "git bisect reset", summary: "Ended bisect session")
    }

    public func fileHistory(repoURL: URL, filePath: String, limit: Int = 50) throws -> ([FileHistoryEntry], GitCommandEvent) {
        let clamped = max(1, min(limit, 200))
        let res = try runGit(cwd: repoURL, args: ["log", "--follow", "-n\(clamped)", "--format=%H\t%h\t%an\t%at\t%s", "--", filePath])
        guard res.succeeded else { return ([], res.event) }
        let entries: [FileHistoryEntry] = res.stdout.split(separator: "\n").compactMap { line in
            let cols = line.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            guard cols.count >= 5 else { return nil }
            return FileHistoryEntry(
                oid: cols[0],
                shortOid: cols[1],
                author: cols[2],
                timestampEpoch: Int64(cols[3]) ?? 0,
                summary: cols[4]
            )
        }
        return (entries, res.event)
    }

    public func readFileAtCommit(repoURL: URL, oid: String, filePath: String) throws -> (String, GitCommandEvent) {
        let spec = "\(oid):\(filePath)"
        let res = try runGit(cwd: repoURL, args: ["show", spec])
        guard res.succeeded else {
            throw GitCliError.commandFailed(command: "git show \(spec)", exitCode: res.exitCode, stderr: res.stderr)
        }
        return (res.stdout, res.event)
    }

    public func blameFile(repoURL: URL, filePath: String) throws -> ([BlameLine], GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["blame", "--line-porcelain", "HEAD", "--", filePath])
        guard res.succeeded else {
            throw GitCliError.commandFailed(command: "git blame \(filePath)", exitCode: res.exitCode, stderr: res.stderr)
        }
        var lines: [BlameLine] = []
        var curOid = ""
        var curLineNo = 0
        var curAuthor = ""
        var curTs: Int64 = 0
        var curSummary = ""

        for rawSub in res.stdout.split(separator: "\n", omittingEmptySubsequences: false) {
            let raw = String(rawSub)
            if raw.hasPrefix("\t") {
                lines.append(BlameLine(
                    lineNo: curLineNo,
                    shortOid: String(curOid.prefix(7)),
                    author: curAuthor,
                    timestampEpoch: curTs,
                    summary: curSummary,
                    content: String(raw.dropFirst())
                ))
            } else if let tok = raw.split(whereSeparator: \.isWhitespace).first, tok.count == 40, tok.allSatisfy(\.isHexDigit) {
                curOid = String(tok)
                let parts = raw.split(whereSeparator: \.isWhitespace).map(String.init)
                curLineNo = (parts.count >= 3 ? Int(parts[2]) : nil) ?? (lines.count + 1)
            } else if raw.hasPrefix("author ") {
                curAuthor = String(raw.dropFirst("author ".count))
            } else if raw.hasPrefix("author-time ") {
                curTs = Int64(raw.dropFirst("author-time ".count).trimmingCharacters(in: .whitespaces)) ?? 0
            } else if raw.hasPrefix("summary ") {
                curSummary = String(raw.dropFirst("summary ".count))
            }
        }
        return (lines, res.event)
    }

    public func pickaxeSearch(repoURL: URL, query: String, isRegex: Bool) throws -> ([PickaxeHit], GitCommandEvent) {
        let flag = isRegex ? "-G" : "-S"
        let res = try runGit(cwd: repoURL, args: ["log", "-n", "50", flag, query, "--format=%H\t%h\t%an\t%at\t%s"])
        guard res.succeeded else { return ([], res.event) }
        let hits: [PickaxeHit] = res.stdout.split(separator: "\n").compactMap { line in
            let cols = line.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            guard cols.count >= 5 else { return nil }
            return PickaxeHit(
                oid: cols[0],
                shortOid: cols[1],
                author: cols[2],
                timestampEpoch: Int64(cols[3]) ?? 0,
                summary: cols[4]
            )
        }
        return (hits, res.event)
    }

    public func debugGitignore(repoURL: URL, filePath: String) throws -> (IgnoreRuleMatch, GitCommandEvent) {
        let res = try runGit(cwd: repoURL, args: ["check-ignore", "-v", "--", filePath])
        let line = res.stdout.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if res.succeeded && !line.isEmpty {
            let pair = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let rulePart = pair.first ?? line
            let matchedPath = pair.count > 1 ? pair[1] : filePath
            let ruleCols = rulePart.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            let sourceFile = ruleCols.count > 0 ? ruleCols[0] : nil
            let lineNo = ruleCols.count > 1 ? Int(ruleCols[1]) : nil
            let pattern = ruleCols.count > 2 ? ruleCols[2] : nil
            return (IgnoreRuleMatch(path: matchedPath, ignored: true, sourceFile: sourceFile, lineNo: lineNo, pattern: pattern), res.event)
        }
        return (IgnoreRuleMatch(path: filePath, ignored: false, sourceFile: nil, lineNo: nil, pattern: nil), res.event)
    }

    public func analyzeRepoBloat(repoURL: URL, limit: Int = 20) throws -> ([BloatObject], GitCommandEvent) {
        let revRes = try runGit(cwd: repoURL, args: ["rev-list", "--objects", "--all"])
        guard revRes.succeeded else { return ([], revRes.event) }

        var oidToPath: [String: String] = [:]
        var oidsInput = ""
        for line in revRes.stdout.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2 else { continue }
            let oid = parts[0]
            let path = parts[1].trimmingCharacters(in: .whitespaces)
            if !path.isEmpty && oidToPath[oid] == nil {
                oidToPath[oid] = path
                oidsInput += oid + "\n"
            }
        }
        guard !oidsInput.isEmpty else { return ([], revRes.event) }

        let catRes = try runGit(
            cwd: repoURL,
            args: ["cat-file", "--batch-check=%(objectname) %(objecttype) %(objectsize)"],
            stdinData: Data(oidsInput.utf8)
        )
        var objects: [BloatObject] = []
        for line in catRes.stdout.split(separator: "\n") {
            let cols = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard cols.count >= 3, cols[1] == "blob", let size = UInt64(cols[2]), let path = oidToPath[cols[0]] else {
                continue
            }
            objects.append(BloatObject(oid: cols[0], sizeBytes: size, path: path))
        }
        objects.sort { $0.sizeBytes > $1.sizeBytes }
        return (Array(objects.prefix(max(1, min(limit, 50)))), catRes.event)
    }

    // MARK: - Forge PRs (gh / glab)

    private func computeChecksState(_ rollup: [[String: Any]]?) -> String {
        guard let items = rollup, !items.isEmpty else { return "none" }
        var hasPending = false
        var hasSuccess = false
        for item in items {
            let conclusion = (item["conclusion"] as? String ?? "").uppercased()
            let state = ((item["state"] as? String) ?? (item["status"] as? String) ?? "").uppercased()
            let tok = conclusion.isEmpty ? state : conclusion
            if ["FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE"].contains(tok) {
                return tok
            }
            if ["PENDING", "IN_PROGRESS", "QUEUED", "WAITING", "REQUESTED"].contains(tok) {
                hasPending = true
            } else if ["SUCCESS", "NEUTRAL", "SKIPPED"].contains(tok) {
                hasSuccess = true
            }
        }
        if hasPending { return "PENDING" }
        if hasSuccess { return "SUCCESS" }
        return "none"
    }

    private func parseGhPrDict(_ d: [String: Any]) -> ForgePullRequest {
        let rollup = d["statusCheckRollup"] as? [[String: Any]]
        let author = (d["author"] as? [String: Any])?["login"] as? String ?? ""
        return ForgePullRequest(
            number: (d["number"] as? NSNumber)?.uint64Value ?? 0,
            title: d["title"] as? String ?? "",
            state: d["state"] as? String ?? "OPEN",
            headRef: d["headRefName"] as? String ?? "",
            author: author,
            url: d["url"] as? String ?? "",
            checksState: computeChecksState(rollup),
            baseRef: d["baseRefName"] as? String ?? "",
            isDraft: d["isDraft"] as? Bool ?? false,
            additions: (d["additions"] as? NSNumber)?.uint64Value ?? 0,
            deletions: (d["deletions"] as? NSNumber)?.uint64Value ?? 0,
            changedFiles: (d["changedFiles"] as? NSNumber)?.uint64Value ?? 0,
            reviewDecision: d["reviewDecision"] as? String ?? "",
            updatedAt: d["updatedAt"] as? String ?? "",
            body: d["body"] as? String ?? ""
        )
    }

    public func fetchForgePrs(repoURL: URL) throws -> ([ForgePullRequest], GitCommandEvent) {
        if let ghRes = try? runProgram(
            "gh",
            cwd: repoURL,
            args: [
                "pr", "list", "--state", "open", "--limit", "25", "--json",
                "number,title,state,headRefName,baseRefName,author,url,statusCheckRollup,isDraft,additions,deletions,changedFiles,reviewDecision,updatedAt,body",
            ],
            timeoutSeconds: 8
        ), ghRes.succeeded,
           let arr = (try? JSONSerialization.jsonObject(with: ghRes.stdoutData)) as? [[String: Any]] {
            return (arr.map(parseGhPrDict), ghRes.event)
        }

        if let glabRes = try? runProgram("glab", cwd: repoURL, args: ["mr", "list", "-F", "json"], timeoutSeconds: 8),
           glabRes.succeeded,
           let arr = (try? JSONSerialization.jsonObject(with: glabRes.stdoutData)) as? [[String: Any]] {
            let prs = arr.map { d in
                ForgePullRequest(
                    number: (d["iid"] as? NSNumber)?.uint64Value ?? 0,
                    title: d["title"] as? String ?? "",
                    state: (d["state"] as? String ?? "opened").uppercased(),
                    headRef: d["source_branch"] as? String ?? "",
                    author: (d["author"] as? [String: Any])?["username"] as? String ?? "",
                    url: d["web_url"] as? String ?? "",
                    checksState: "none",
                    baseRef: d["target_branch"] as? String ?? "",
                    isDraft: d["draft"] as? Bool ?? false,
                    updatedAt: d["updated_at"] as? String ?? "",
                    body: d["description"] as? String ?? ""
                )
            }
            return (prs, glabRes.event)
        }

        let rem = try runGit(cwd: repoURL, args: ["remote", "-v"])
        return ([], rem.event)
    }

    public func getPrDetail(repoURL: URL, prNumber: UInt64) throws -> (PrDetail, GitCommandEvent) {
        let res = try runProgram(
            "gh",
            cwd: repoURL,
            args: [
                "pr", "view", "\(prNumber)", "--json",
                "number,title,state,headRefName,baseRefName,author,url,statusCheckRollup,isDraft,additions,deletions,changedFiles,reviewDecision,updatedAt,body,files",
            ],
            timeoutSeconds: 10
        )
        guard res.succeeded else {
            throw GitCliError.commandFailed(command: "gh pr view \(prNumber)", exitCode: res.exitCode, stderr: res.stderr)
        }
        guard let dict = (try? JSONSerialization.jsonObject(with: res.stdoutData)) as? [String: Any] else {
            throw GitCliError.commandFailed(command: "gh pr view \(prNumber)", exitCode: 1, stderr: "Invalid JSON from gh pr view")
        }
        let pr = parseGhPrDict(dict)
        let checks = (dict["statusCheckRollup"] as? [[String: Any]] ?? []).map { item in
            PrCheckItem(
                name: (item["name"] as? String) ?? (item["context"] as? String) ?? "Check",
                status: (item["status"] as? String) ?? (item["state"] as? String) ?? "",
                conclusion: item["conclusion"] as? String ?? ""
            )
        }
        let files: [CommitChangedFile] = (dict["files"] as? [[String: Any]] ?? []).compactMap { item in
            guard let path = item["path"] as? String else { return nil }
            return CommitChangedFile(
                path: path,
                status: "M",
                additions: item["additions"] as? Int ?? 0,
                deletions: item["deletions"] as? Int ?? 0
            )
        }
        return (PrDetail(pr: pr, checks: checks, files: files), res.event)
    }

    public func getPrFileDiff(repoURL: URL, prNumber: UInt64, filePath: String) throws -> (FileDiff, GitCommandEvent) {
        let res = try runProgram("gh", cwd: repoURL, args: ["pr", "diff", "\(prNumber)"], timeoutSeconds: 12)
        guard res.succeeded else {
            throw GitCliError.commandFailed(command: "gh pr diff \(prNumber)", exitCode: res.exitCode, stderr: res.stderr)
        }
        let slice = DiffEngine.extractFileDiffFromPatch(multiPatch: res.stdout, targetPath: filePath)
        return (DiffEngine.parseUnifiedDiff(path: filePath, rawDiff: slice, staged: false), res.event)
    }

    public func checkoutPr(repoURL: URL, prNumber: UInt64, headRef: String) throws -> MutationResult {
        if let res = try? runProgram("gh", cwd: repoURL, args: ["pr", "checkout", "\(prNumber)"], timeoutSeconds: 15), res.succeeded {
            return try ensureSuccess(res, command: "gh pr checkout", summary: "Checked out PR #\(prNumber)")
        }
        _ = try? runGit(cwd: repoURL, args: ["fetch", "origin", headRef])
        let res = try runGit(cwd: repoURL, args: ["checkout", headRef])
        return try ensureSuccess(res, command: "git checkout", summary: "Checked out \(headRef) for PR #\(prNumber)")
    }

    public func openPrWorktree(repoURL: URL, prNumber: UInt64, headRef: String, worktreePath: String) throws -> MutationResult {
        let tail = headRef.split(separator: "/").last.map(String.init) ?? headRef
        let cleaned = String(tail.map { ($0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")) ? $0 : "-" })
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let suffix = cleaned.isEmpty ? "head" : String(cleaned.prefix(36))
        let localBranch = "pr-\(prNumber)-\(suffix)"
        let pullRefspec = "pull/\(prNumber)/head:\(localBranch)"

        let branchToUse: String
        if let fetchRes = try? runGit(cwd: repoURL, args: ["fetch", "origin", pullRefspec], timeoutSeconds: 15), fetchRes.succeeded {
            branchToUse = localBranch
        } else {
            if !headRef.trimmingCharacters(in: .whitespaces).isEmpty {
                _ = try? runGit(cwd: repoURL, args: ["fetch", "origin", "\(headRef):\(localBranch)"], timeoutSeconds: 15)
            }
            if (try? runGit(cwd: repoURL, args: ["rev-parse", "--verify", "refs/heads/\(localBranch)"]).succeeded) == true {
                branchToUse = localBranch
            } else {
                branchToUse = headRef
            }
        }
        let res = try runGit(cwd: repoURL, args: ["worktree", "add", worktreePath, branchToUse])
        return try ensureSuccess(res, command: "git worktree add", summary: "Opened PR #\(prNumber) worktree at \(worktreePath)")
    }

    // MARK: - Git Config Settings (Global & Local)

    private func resolveConfigCwd(repoPath: String?, global: Bool) -> URL {
        if !global, let p = repoPath {
            return URL(fileURLWithPath: p)
        }
        if let p = repoPath, FileManager.default.fileExists(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public func readGitConfigSettings(repoPath: String?, global: Bool) throws -> (GitConfigSettings, GitCommandEvent) {
        let cwd = resolveConfigCwd(repoPath: repoPath, global: global)
        let scopeFlag = global ? "--global" : "--local"
        let res = try runGit(cwd: cwd, args: ["config", scopeFlag, "--list"])

        let settings = GitConfigSettings(
            scope: global ? "global" : "local",
            userName: readGitConfigValue(cwd: cwd, key: "user.name", scopeFlag: scopeFlag),
            userEmail: readGitConfigValue(cwd: cwd, key: "user.email", scopeFlag: scopeFlag),
            defaultBranch: readGitConfigValue(cwd: cwd, key: "init.defaultBranch", scopeFlag: scopeFlag),
            pullRebase: readGitConfigValue(cwd: cwd, key: "pull.rebase", scopeFlag: scopeFlag),
            fetchPrune: readGitConfigValue(cwd: cwd, key: "fetch.prune", scopeFlag: scopeFlag),
            coreAutocrlf: readGitConfigValue(cwd: cwd, key: "core.autocrlf", scopeFlag: scopeFlag),
            commitGpgsign: readGitConfigValue(cwd: cwd, key: "commit.gpgsign", scopeFlag: scopeFlag),
            pushAutoSetupRemote: readGitConfigValue(cwd: cwd, key: "push.autoSetupRemote", scopeFlag: scopeFlag)
        )
        return (settings, res.event)
    }

    public func writeGitConfigSettings(repoPath: String?, global: Bool, config: GitConfigSettings) throws -> MutationResult {
        let cwd = resolveConfigCwd(repoPath: repoPath, global: global)
        let scopeFlag = global ? "--global" : "--local"
        let pairs: [(String, String?)] = [
            ("user.name", config.userName),
            ("user.email", config.userEmail),
            ("init.defaultBranch", config.defaultBranch),
            ("pull.rebase", config.pullRebase),
            ("fetch.prune", config.fetchPrune),
            ("core.autocrlf", config.coreAutocrlf),
            ("commit.gpgsign", config.commitGpgsign),
            ("push.autoSetupRemote", config.pushAutoSetupRemote),
        ]

        var lastEv: GitCommandEvent?
        for (key, rawVal) in pairs {
            if let val = rawVal?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
                let res = try runGit(cwd: cwd, args: ["config", scopeFlag, key, val])
                lastEv = res.event
                if !res.succeeded {
                    return try ensureSuccess(res, command: "git config \(scopeFlag) \(key)", summary: "")
                }
            } else {
                let res = try runGit(cwd: cwd, args: ["config", scopeFlag, "--unset", key])
                lastEv = res.event
                if !res.succeeded && res.exitCode != 5 {
                    return try ensureSuccess(res, command: "git config \(scopeFlag) --unset \(key)", summary: "")
                }
            }
        }

        let ev: GitCommandEvent
        if let lastEv {
            ev = lastEv
        } else {
            ev = try runGit(cwd: cwd, args: ["config", scopeFlag, "--list"]).event
        }
        return MutationResult(
            ok: true,
            summary: "Saved \(global ? "global" : "repository") Git configuration",
            commandEvent: ev
        )
    }

    public func batchFetchRepos(repoPaths: [String]) -> [BatchFetchEntry] {
        repoPaths.map { path in
            let url = URL(fileURLWithPath: path)
            do {
                let res = try runGit(cwd: url, args: ["fetch", "--all", "--prune"], timeoutSeconds: 15)
                if res.succeeded {
                    return BatchFetchEntry(repoPath: path, ok: true, message: "Fetched")
                }
                return BatchFetchEntry(repoPath: path, ok: false, message: res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                return BatchFetchEntry(repoPath: path, ok: false, message: error.localizedDescription)
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
