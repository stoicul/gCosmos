import Foundation

// MARK: - Core Repo & Graph Models

public struct BranchRef: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let fullName: String
    public let targetOid: String
    public let isHead: Bool
    public let isRemote: Bool
    public let lastCommitEpoch: Int64

    public var id: String { fullName }

    public init(
        name: String,
        fullName: String,
        targetOid: String,
        isHead: Bool,
        isRemote: Bool,
        lastCommitEpoch: Int64 = 0
    ) {
        self.name = name
        self.fullName = fullName
        self.targetOid = targetOid
        self.isHead = isHead
        self.isRemote = isRemote
        self.lastCommitEpoch = lastCommitEpoch
    }
}

public struct TagRef: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let targetOid: String

    public var id: String { name }

    public init(name: String, targetOid: String) {
        self.name = name
        self.targetOid = targetOid
    }
}

public struct RepoSummary: Identifiable, Hashable, Codable, Sendable {
    public let rootPath: String
    public let gitDir: String
    public let repoName: String
    public let headRef: String?
    public let headOid: String?
    public let isDetached: Bool
    public let localBranches: [BranchRef]
    public let remoteBranches: [BranchRef]
    public let tags: [TagRef]
    public let remotes: [String]
    public let dirtyCount: Int
    public let untrackedCount: Int
    public let hasIndexLock: Bool
    public let lastActivityEpoch: Int64

    public var id: String { rootPath }

    public init(
        rootPath: String,
        gitDir: String,
        repoName: String,
        headRef: String?,
        headOid: String?,
        isDetached: Bool,
        localBranches: [BranchRef],
        remoteBranches: [BranchRef],
        tags: [TagRef],
        remotes: [String],
        dirtyCount: Int,
        untrackedCount: Int,
        hasIndexLock: Bool,
        lastActivityEpoch: Int64 = 0
    ) {
        self.rootPath = rootPath
        self.gitDir = gitDir
        self.repoName = repoName
        self.headRef = headRef
        self.headOid = headOid
        self.isDetached = isDetached
        self.localBranches = localBranches
        self.remoteBranches = remoteBranches
        self.tags = tags
        self.remotes = remotes
        self.dirtyCount = dirtyCount
        self.untrackedCount = untrackedCount
        self.hasIndexLock = hasIndexLock
        self.lastActivityEpoch = lastActivityEpoch
    }
}

public struct CommitNode: Identifiable, Hashable, Codable, Sendable {
    public let oid: String
    public let shortOid: String
    public let parents: [String]
    public let authorName: String
    public let authorEmail: String
    public let timestampEpoch: Int64
    public let summary: String
    public let refs: [String]

    public var id: String { oid }

    public init(
        oid: String,
        shortOid: String,
        parents: [String],
        authorName: String,
        authorEmail: String,
        timestampEpoch: Int64,
        summary: String,
        refs: [String]
    ) {
        self.oid = oid
        self.shortOid = shortOid
        self.parents = parents
        self.authorName = authorName
        self.authorEmail = authorEmail
        self.timestampEpoch = timestampEpoch
        self.summary = summary
        self.refs = refs
    }
}

public struct GraphEdge: Hashable, Codable, Sendable {
    public let fromLane: Int
    public let toLane: Int
    public let toRow: Int
    public let colorIndex: Int
    public let isMerge: Bool

    public init(fromLane: Int, toLane: Int, toRow: Int, colorIndex: Int, isMerge: Bool) {
        self.fromLane = fromLane
        self.toLane = toLane
        self.toRow = toRow
        self.colorIndex = colorIndex
        self.isMerge = isMerge
    }
}

public struct GraphRow: Identifiable, Hashable, Codable, Sendable {
    public let commit: CommitNode
    public let lane: Int
    public let colorIndex: Int
    public let edges: [GraphEdge]

    public var id: String { commit.oid }

    public init(commit: CommitNode, lane: Int, colorIndex: Int, edges: [GraphEdge]) {
        self.commit = commit
        self.lane = lane
        self.colorIndex = colorIndex
        self.edges = edges
    }
}

public struct GraphLayout: Hashable, Codable, Sendable {
    public let rows: [GraphRow]
    public let maxLanes: Int

    public init(rows: [GraphRow], maxLanes: Int) {
        self.rows = rows
        self.maxLanes = maxLanes
    }
}

public enum ZoomOrbit: String, CaseIterable, Identifiable, Codable, Sendable {
    case macro
    case standard
    case micro

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .macro: return "Macro"
        case .standard: return "Standard"
        case .micro: return "Micro"
        }
    }
}

public struct MacroCapsule: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let count: Int
    public let headOid: String
    public let tailOid: String
    public let startRow: Int
    public let endRow: Int
    public let authors: [String]
    public let summaryHint: String

    public init(
        id: String,
        count: Int,
        headOid: String,
        tailOid: String,
        startRow: Int,
        endRow: Int,
        authors: [String],
        summaryHint: String
    ) {
        self.id = id
        self.count = count
        self.headOid = headOid
        self.tailOid = tailOid
        self.startRow = startRow
        self.endRow = endRow
        self.authors = authors
        self.summaryHint = summaryHint
    }
}

// MARK: - Working Tree & Diff Models

public enum FileStatusKind: String, Codable, Sendable {
    case modified
    case added
    case deleted
    case renamed
    case untracked
    case conflicted
}

public struct WorkingTreeFile: Identifiable, Hashable, Codable, Sendable {
    public let path: String
    public let status: FileStatusKind
    public let staged: Bool

    public var id: String { "\(staged)-\(path)" }

    public init(path: String, status: FileStatusKind, staged: Bool) {
        self.path = path
        self.status = status
        self.staged = staged
    }
}

public enum DiffLineKind: String, Codable, Sendable {
    case context
    case added
    case removed
}

public struct WordSpan: Hashable, Codable, Sendable {
    public let start: Int
    public let end: Int
    public let emphasized: Bool

    public init(start: Int, end: Int, emphasized: Bool) {
        self.start = start
        self.end = end
        self.emphasized = emphasized
    }
}

public struct DiffLine: Hashable, Codable, Sendable {
    public let kind: DiffLineKind
    public let oldLineNo: Int?
    public let newLineNo: Int?
    public let content: String
    public let spans: [WordSpan]

    public init(kind: DiffLineKind, oldLineNo: Int?, newLineNo: Int?, content: String, spans: [WordSpan] = []) {
        self.kind = kind
        self.oldLineNo = oldLineNo
        self.newLineNo = newLineNo
        self.content = content
        self.spans = spans
    }
}

public struct DiffHunk: Identifiable, Hashable, Codable, Sendable {
    public let index: Int
    public let header: String
    public let oldStart: Int
    public let oldLines: Int
    public let newStart: Int
    public let newLines: Int
    public let lines: [DiffLine]

    public var id: Int { index }

    public init(
        index: Int,
        header: String,
        oldStart: Int,
        oldLines: Int,
        newStart: Int,
        newLines: Int,
        lines: [DiffLine]
    ) {
        self.index = index
        self.header = header
        self.oldStart = oldStart
        self.oldLines = oldLines
        self.newStart = newStart
        self.newLines = newLines
        self.lines = lines
    }
}

public struct FileDiff: Hashable, Codable, Sendable {
    public let path: String
    public let oldPath: String?
    public let isBinary: Bool
    public let staged: Bool
    public let additions: Int
    public let deletions: Int
    public let hunks: [DiffHunk]
    public let rawPatch: String

    public init(
        path: String,
        oldPath: String?,
        isBinary: Bool,
        staged: Bool,
        additions: Int,
        deletions: Int,
        hunks: [DiffHunk],
        rawPatch: String
    ) {
        self.path = path
        self.oldPath = oldPath
        self.isBinary = isBinary
        self.staged = staged
        self.additions = additions
        self.deletions = deletions
        self.hunks = hunks
        self.rawPatch = rawPatch
    }
}

public enum DiffViewMode: String, CaseIterable, Codable, Sendable {
    case unified
    case split
}

public struct ImageDiffData: Hashable, Codable, Sendable {
    public let path: String
    public let mimeType: String
    public let oldData: Data?
    public let newData: Data?

    public init(path: String, mimeType: String, oldData: Data?, newData: Data?) {
        self.path = path
        self.mimeType = mimeType
        self.oldData = oldData
        self.newData = newData
    }
}

public struct CommitChangedFile: Identifiable, Hashable, Codable, Sendable {
    public let path: String
    public let status: String
    public let additions: Int
    public let deletions: Int

    public var id: String { path }

    public init(path: String, status: String, additions: Int, deletions: Int) {
        self.path = path
        self.status = status
        self.additions = additions
        self.deletions = deletions
    }
}

public struct CommitDetail: Hashable, Codable, Sendable {
    public let commit: CommitNode
    public let body: String
    public let files: [CommitChangedFile]

    public init(commit: CommitNode, body: String, files: [CommitChangedFile]) {
        self.commit = commit
        self.body = body
        self.files = files
    }
}

public struct BranchNetSummary: Hashable, Codable, Sendable {
    public let baseRef: String
    public let baseOid: String
    public let headOid: String
    public let commitCount: Int
    public let files: [CommitChangedFile]
    public let totalAdditions: Int
    public let totalDeletions: Int

    public init(
        baseRef: String,
        baseOid: String,
        headOid: String,
        commitCount: Int,
        files: [CommitChangedFile],
        totalAdditions: Int,
        totalDeletions: Int
    ) {
        self.baseRef = baseRef
        self.baseOid = baseOid
        self.headOid = headOid
        self.commitCount = commitCount
        self.files = files
        self.totalAdditions = totalAdditions
        self.totalDeletions = totalDeletions
    }
}

// MARK: - Command Events, Mutations & Dry Run

public struct GitCommandEvent: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let program: String
    public let argsRedacted: [String]
    public let cwd: String
    public let durationMs: Int
    public let exitCode: Int32
    public let stdoutPreview: String
    public let stderrPreview: String
    public let timestampUtc: String

    public init(
        id: String = UUID().uuidString,
        program: String,
        argsRedacted: [String],
        cwd: String,
        durationMs: Int,
        exitCode: Int32,
        stdoutPreview: String,
        stderrPreview: String,
        timestampUtc: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.program = program
        self.argsRedacted = argsRedacted
        self.cwd = cwd
        self.durationMs = durationMs
        self.exitCode = exitCode
        self.stdoutPreview = stdoutPreview
        self.stderrPreview = stderrPreview
        self.timestampUtc = timestampUtc
    }
}

public struct MutationResult: Hashable, Codable, Sendable {
    public let ok: Bool
    public let summary: String
    public let commandEvent: GitCommandEvent

    public init(ok: Bool, summary: String, commandEvent: GitCommandEvent) {
        self.ok = ok
        self.summary = summary
        self.commandEvent = commandEvent
    }
}

public enum DryRunOutcome: Hashable, Codable, Sendable {
    case cleanMerge(treeOid: String)
    case conflicts(conflictedPaths: [String], messages: [String])
    case unsupported(reason: String)
    case error(message: String)
}

public struct DryRunPreview: Hashable, Codable, Sendable {
    public let baseRef: String
    public let headRef: String
    public let outcome: DryRunOutcome
    public let durationMs: Int

    public init(baseRef: String, headRef: String, outcome: DryRunOutcome, durationMs: Int) {
        self.baseRef = baseRef
        self.headRef = headRef
        self.outcome = outcome
        self.durationMs = durationMs
    }
}

// MARK: - Stashes, Lanes & Time Machine

public struct StashEntry: Identifiable, Hashable, Codable, Sendable {
    public let index: Int
    public let reference: String
    public let message: String
    public let oid: String

    public var id: String { reference }

    public init(index: Int, reference: String, message: String, oid: String) {
        self.index = index
        self.reference = reference
        self.message = message
        self.oid = oid
    }
}

public enum StagingLaneKind: String, Codable, Sendable {
    case bucket
    case quarantine
}

public struct StagingLane: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public let kind: StagingLaneKind
    public var color: String
    public var draftSummary: String
    public var draftBody: String
    public var files: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, kind, color
        case draftSummary = "draft_summary"
        case draftBody = "draft_body"
        case files
    }

    public init(
        id: String,
        name: String,
        kind: StagingLaneKind,
        color: String,
        draftSummary: String = "",
        draftBody: String = "",
        files: [String] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.color = color
        self.draftSummary = draftSummary
        self.draftBody = draftBody
        self.files = files
    }
}

public struct SnapshotEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let timestampUtc: String
    public let actionLabel: String
    public let headRef: String?
    public let headOid: String?
    public let worktreeTreeOid: String?
    public let snapshotRef: String?
    public let dirtyCount: Int

    enum CodingKeys: String, CodingKey {
        case id
        case timestampUtc = "timestamp_utc"
        case actionLabel = "action_label"
        case headRef = "head_ref"
        case headOid = "head_oid"
        case worktreeTreeOid = "worktree_tree_oid"
        case snapshotRef = "snapshot_ref"
        case dirtyCount = "dirty_count"
    }

    public init(
        id: String,
        timestampUtc: String,
        actionLabel: String,
        headRef: String?,
        headOid: String?,
        worktreeTreeOid: String?,
        snapshotRef: String?,
        dirtyCount: Int
    ) {
        self.id = id
        self.timestampUtc = timestampUtc
        self.actionLabel = actionLabel
        self.headRef = headRef
        self.headOid = headOid
        self.worktreeTreeOid = worktreeTreeOid
        self.snapshotRef = snapshotRef
        self.dirtyCount = dirtyCount
    }
}

// MARK: - Phase 4: Conflicts, Visual Rebase & Smart Absorb

public enum ActiveOperation: String, Codable, Sendable {
    case none
    case merge
    case rebase
    case cherryPick
    case revert
}

public struct ConflictBlameHint: Hashable, Codable, Sendable {
    public let shortOid: String
    public let author: String
    public let relativeTime: String
    public let summary: String

    public init(shortOid: String, author: String, relativeTime: String, summary: String) {
        self.shortOid = shortOid
        self.author = author
        self.relativeTime = relativeTime
        self.summary = summary
    }
}

public enum ConflictSegment: Identifiable, Hashable, Codable, Sendable {
    case clean(id: String, text: String)
    case conflict(
        id: String,
        startLine: Int,
        oursLabel: String,
        theirsLabel: String,
        oursLines: String,
        baseLines: String?,
        theirsLines: String,
        trivialSuggestion: String?
    )

    public var id: String {
        switch self {
        case .clean(let id, _): return id
        case .conflict(let id, _, _, _, _, _, _, _): return id
        }
    }
}

public struct ConflictFileDetail: Hashable, Codable, Sendable {
    public let path: String
    public let segments: [ConflictSegment]
    public let conflictCount: Int
    public let oursBlame: ConflictBlameHint?
    public let theirsBlame: ConflictBlameHint?

    public init(
        path: String,
        segments: [ConflictSegment],
        conflictCount: Int,
        oursBlame: ConflictBlameHint?,
        theirsBlame: ConflictBlameHint?
    ) {
        self.path = path
        self.segments = segments
        self.conflictCount = conflictCount
        self.oursBlame = oursBlame
        self.theirsBlame = theirsBlame
    }
}

public enum RebaseAction: String, CaseIterable, Codable, Sendable {
    case pick
    case reword
    case squash
    case fixup
    case drop

    public var label: String {
        rawValue.capitalized
    }
}

public struct RebasePlanItem: Identifiable, Hashable, Codable, Sendable {
    public let oid: String
    public let shortOid: String
    public let authorName: String
    public let summary: String
    public var action: RebaseAction
    public var newMessage: String?

    public var id: String { oid }

    public init(
        oid: String,
        shortOid: String,
        authorName: String,
        summary: String,
        action: RebaseAction = .pick,
        newMessage: String? = nil
    ) {
        self.oid = oid
        self.shortOid = shortOid
        self.authorName = authorName
        self.summary = summary
        self.action = action
        self.newMessage = newMessage
    }
}

public struct AbsorbSuggestion: Identifiable, Hashable, Codable, Sendable {
    public let filePath: String
    public let hunkIndex: Int
    public let hunkHeader: String
    public let targetOid: String
    public let targetShortOid: String
    public let targetSummary: String

    public var id: String { "\(filePath)-\(hunkIndex)" }

    public init(
        filePath: String,
        hunkIndex: Int,
        hunkHeader: String,
        targetOid: String,
        targetShortOid: String,
        targetSummary: String
    ) {
        self.filePath = filePath
        self.hunkIndex = hunkIndex
        self.hunkHeader = hunkHeader
        self.targetOid = targetOid
        self.targetShortOid = targetShortOid
        self.targetSummary = targetSummary
    }
}

// MARK: - Phase 5: Worktree Orbit, Stacks, Submodules & LFS

public struct WorktreeInfo: Identifiable, Hashable, Codable, Sendable {
    public let path: String
    public let headOid: String
    public let branch: String?
    public let isMain: Bool
    public let isDetached: Bool
    public let isPrunable: Bool
    public let dirtyCount: Int
    public let lastActivityEpoch: Int64

    public var id: String { path }

    public init(
        path: String,
        headOid: String,
        branch: String?,
        isMain: Bool,
        isDetached: Bool,
        isPrunable: Bool,
        dirtyCount: Int = 0,
        lastActivityEpoch: Int64 = 0
    ) {
        self.path = path
        self.headOid = headOid
        self.branch = branch
        self.isMain = isMain
        self.isDetached = isDetached
        self.isPrunable = isPrunable
        self.dirtyCount = dirtyCount
        self.lastActivityEpoch = lastActivityEpoch
    }
}

public struct StackBranchNode: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let parentBranch: String?
    public let aheadOfParent: Int
    public let isHead: Bool

    public var id: String { name }

    public init(name: String, parentBranch: String?, aheadOfParent: Int, isHead: Bool) {
        self.name = name
        self.parentBranch = parentBranch
        self.aheadOfParent = aheadOfParent
        self.isHead = isHead
    }
}

public struct SubmoduleInfo: Identifiable, Hashable, Codable, Sendable {
    public let path: String
    public let oid: String
    public let status: String
    public let describe: String

    public var id: String { path }

    public init(path: String, oid: String, status: String, describe: String) {
        self.path = path
        self.oid = oid
        self.status = status
        self.describe = describe
    }
}

public struct LfsStatusInfo: Hashable, Codable, Sendable {
    public let installed: Bool
    public let version: String?
    public let trackedPatterns: [String]
    public let trackedFilesCount: Int

    public init(installed: Bool, version: String?, trackedPatterns: [String], trackedFilesCount: Int) {
        self.installed = installed
        self.version = version
        self.trackedPatterns = trackedPatterns
        self.trackedFilesCount = trackedFilesCount
    }
}

// MARK: - Phase 6: Bisect, Archaeology, PRs & Doctor

public struct BisectState: Hashable, Codable, Sendable {
    public let active: Bool
    public let currentOid: String?
    public let logLines: [String]

    public init(active: Bool, currentOid: String?, logLines: [String]) {
        self.active = active
        self.currentOid = currentOid
        self.logLines = logLines
    }
}

public struct FileHistoryEntry: Identifiable, Hashable, Codable, Sendable {
    public let oid: String
    public let shortOid: String
    public let author: String
    public let timestampEpoch: Int64
    public let summary: String

    public var id: String { oid }

    public init(oid: String, shortOid: String, author: String, timestampEpoch: Int64, summary: String) {
        self.oid = oid
        self.shortOid = shortOid
        self.author = author
        self.timestampEpoch = timestampEpoch
        self.summary = summary
    }
}

public struct BlameLine: Identifiable, Hashable, Codable, Sendable {
    public let lineNo: Int
    public let shortOid: String
    public let author: String
    public let timestampEpoch: Int64
    public let summary: String
    public let content: String

    public var id: Int { lineNo }

    public init(lineNo: Int, shortOid: String, author: String, timestampEpoch: Int64, summary: String, content: String) {
        self.lineNo = lineNo
        self.shortOid = shortOid
        self.author = author
        self.timestampEpoch = timestampEpoch
        self.summary = summary
        self.content = content
    }
}

public struct PickaxeHit: Identifiable, Hashable, Codable, Sendable {
    public let oid: String
    public let shortOid: String
    public let author: String
    public let timestampEpoch: Int64
    public let summary: String

    public var id: String { oid }

    public init(oid: String, shortOid: String, author: String, timestampEpoch: Int64, summary: String) {
        self.oid = oid
        self.shortOid = shortOid
        self.author = author
        self.timestampEpoch = timestampEpoch
        self.summary = summary
    }
}

public struct IgnoreRuleMatch: Hashable, Codable, Sendable {
    public let path: String
    public let ignored: Bool
    public let sourceFile: String?
    public let lineNo: Int?
    public let pattern: String?

    public init(path: String, ignored: Bool, sourceFile: String?, lineNo: Int?, pattern: String?) {
        self.path = path
        self.ignored = ignored
        self.sourceFile = sourceFile
        self.lineNo = lineNo
        self.pattern = pattern
    }
}

public struct BloatObject: Identifiable, Hashable, Codable, Sendable {
    public let oid: String
    public let sizeBytes: UInt64
    public let path: String

    public var id: String { oid }

    public init(oid: String, sizeBytes: UInt64, path: String) {
        self.oid = oid
        self.sizeBytes = sizeBytes
        self.path = path
    }
}

public struct ForgePullRequest: Identifiable, Hashable, Codable, Sendable {
    public let number: UInt64
    public let title: String
    public let state: String
    public let headRef: String
    public let author: String
    public let url: String
    public let checksState: String
    public let baseRef: String
    public let isDraft: Bool
    public let additions: UInt64
    public let deletions: UInt64
    public let changedFiles: UInt64
    public let reviewDecision: String
    public let updatedAt: String
    public let body: String

    public var id: UInt64 { number }

    public init(
        number: UInt64,
        title: String,
        state: String,
        headRef: String,
        author: String,
        url: String,
        checksState: String,
        baseRef: String = "",
        isDraft: Bool = false,
        additions: UInt64 = 0,
        deletions: UInt64 = 0,
        changedFiles: UInt64 = 0,
        reviewDecision: String = "",
        updatedAt: String = "",
        body: String = ""
    ) {
        self.number = number
        self.title = title
        self.state = state
        self.headRef = headRef
        self.author = author
        self.url = url
        self.checksState = checksState
        self.baseRef = baseRef
        self.isDraft = isDraft
        self.additions = additions
        self.deletions = deletions
        self.changedFiles = changedFiles
        self.reviewDecision = reviewDecision
        self.updatedAt = updatedAt
        self.body = body
    }
}

public struct PrCheckItem: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let status: String
    public let conclusion: String

    public var id: String { "\(name)-\(status)-\(conclusion)" }

    public init(name: String, status: String, conclusion: String) {
        self.name = name
        self.status = status
        self.conclusion = conclusion
    }
}

public struct PrDetail: Hashable, Codable, Sendable {
    public let pr: ForgePullRequest
    public let checks: [PrCheckItem]
    public let files: [CommitChangedFile]

    public init(pr: ForgePullRequest, checks: [PrCheckItem], files: [CommitChangedFile]) {
        self.pr = pr
        self.checks = checks
        self.files = files
    }
}

public enum CheckSeverity: String, Codable, Sendable {
    case ok
    case warn
    case error
    case info
}

public struct DoctorCheck: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let severity: CheckSeverity
    public let summary: String
    public let detail: String
    public let suggestion: String?

    public init(id: String, title: String, severity: CheckSeverity, summary: String, detail: String, suggestion: String?) {
        self.id = id
        self.title = title
        self.severity = severity
        self.summary = summary
        self.detail = detail
        self.suggestion = suggestion
    }
}

public struct ForgeCliStatus: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let installed: Bool
    public let version: String?
    public let authenticated: Bool
    public let accountHint: String?

    public var id: String { name }

    public init(name: String, installed: Bool, version: String?, authenticated: Bool, accountHint: String?) {
        self.name = name
        self.installed = installed
        self.version = version
        self.authenticated = authenticated
        self.accountHint = accountHint
    }
}

public struct DoctorReport: Hashable, Codable, Sendable {
    public let gitPath: String?
    public let gitVersion: String?
    public let supportsMergeTree: Bool
    public let supportsUpdateRefs: Bool
    public let forgeClis: [ForgeCliStatus]
    public let checks: [DoctorCheck]

    public init(
        gitPath: String?,
        gitVersion: String?,
        supportsMergeTree: Bool,
        supportsUpdateRefs: Bool,
        forgeClis: [ForgeCliStatus],
        checks: [DoctorCheck]
    ) {
        self.gitPath = gitPath
        self.gitVersion = gitVersion
        self.supportsMergeTree = supportsMergeTree
        self.supportsUpdateRefs = supportsUpdateRefs
        self.forgeClis = forgeClis
        self.checks = checks
    }
}

public struct BatchFetchEntry: Identifiable, Hashable, Codable, Sendable {
    public let repoPath: String
    public let ok: Bool
    public let message: String

    public var id: String { repoPath }

    public init(repoPath: String, ok: Bool, message: String) {
        self.repoPath = repoPath
        self.ok = ok
        self.message = message
    }
}

// MARK: - Settings, Navigation & v0.3.0 Tabs

public struct GitConfigSettings: Hashable, Codable, Sendable {
    public var scope: String
    public var userName: String?
    public var userEmail: String?
    public var defaultBranch: String?
    public var pullRebase: String?
    public var fetchPrune: String?
    public var coreAutocrlf: String?
    public var commitGpgsign: String?
    public var pushAutoSetupRemote: String?

    public init(
        scope: String = "global",
        userName: String? = nil,
        userEmail: String? = nil,
        defaultBranch: String? = nil,
        pullRebase: String? = nil,
        fetchPrune: String? = nil,
        coreAutocrlf: String? = nil,
        commitGpgsign: String? = nil,
        pushAutoSetupRemote: String? = nil
    ) {
        self.scope = scope
        self.userName = userName
        self.userEmail = userEmail
        self.defaultBranch = defaultBranch
        self.pullRebase = pullRebase
        self.fetchPrune = fetchPrune
        self.coreAutocrlf = coreAutocrlf
        self.commitGpgsign = commitGpgsign
        self.pushAutoSetupRemote = pushAutoSetupRemote
    }
}

public enum BackdropEffect: String, CaseIterable, Codable, Sendable {
    case none
    case acrylic
    case mica
    case tabbed

    public var macLabel: String {
        switch self {
        case .none: return "None (Clear)"
        case .acrylic: return "HUD Blur (Translucent)"
        case .mica: return "Sidebar Vibrancy (Desktop Tint)"
        case .tabbed: return "Under-Window Glass"
        }
    }
}

public enum AmbientEffect: String, CaseIterable, Codable, Sendable {
    case none
    case snowfall

    public var label: String {
        switch self {
        case .none: return "None (Standard)"
        case .snowfall: return "Winter (Snowfall)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .none: return "Off"
        case .snowfall: return "Winter"
        }
    }
}

public enum PreferredTerminal: String, CaseIterable, Codable, Sendable {
    case tcosmos
    case terminal
    case iterm2

    public var label: String {
        switch self {
        case .tcosmos: return "tCosmos (if installed)"
        case .terminal: return "Terminal.app"
        case .iterm2: return "iTerm2"
        }
    }
}

public struct ProjectAppearanceOverride: Hashable, Codable, Sendable {
    public var themeId: String?
    public var accentColor: String?
    public var surfaceOpacity: Double?
    public var ambientEffect: AmbientEffect?
    public var ambientEffectIntensity: Double?

    public init(
        themeId: String? = nil,
        accentColor: String? = nil,
        surfaceOpacity: Double? = nil,
        ambientEffect: AmbientEffect? = nil,
        ambientEffectIntensity: Double? = nil
    ) {
        self.themeId = themeId
        self.accentColor = accentColor
        self.surfaceOpacity = surfaceOpacity
        self.ambientEffect = ambientEffect
        self.ambientEffectIntensity = ambientEffectIntensity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.themeId = (try? c.decodeIfPresent(String.self, forKey: .themeId)) ?? nil
        self.accentColor = (try? c.decodeIfPresent(String.self, forKey: .accentColor)) ?? nil
        self.surfaceOpacity = (try? c.decodeIfPresent(Double.self, forKey: .surfaceOpacity)) ?? nil
        self.ambientEffect = (try? c.decodeIfPresent(AmbientEffect.self, forKey: .ambientEffect)) ?? nil
        self.ambientEffectIntensity = (try? c.decodeIfPresent(Double.self, forKey: .ambientEffectIntensity)) ?? nil
    }
}

public struct WorkspaceFolder: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var path: String
    public var maxDepth: Int
    public var isCollapsed: Bool

    public init(
        id: String = UUID().uuidString,
        name: String? = nil,
        path: String,
        maxDepth: Int = 3,
        isCollapsed: Bool = false
    ) {
        self.id = id
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        self.path = trimmed
        let fallbackName = URL(fileURLWithPath: trimmed).lastPathComponent
        self.name = (name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? name!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (fallbackName.isEmpty ? "Workspace" : fallbackName)
        self.maxDepth = max(1, min(6, maxDepth))
        self.isCollapsed = isCollapsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawPath = (try? c.decodeIfPresent(String.self, forKey: .path)) ?? ""
        let rawId = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        let rawName = try? c.decodeIfPresent(String.self, forKey: .name)
        let rawDepth = (try? c.decodeIfPresent(Int.self, forKey: .maxDepth)) ?? 3
        let rawCollapsed = (try? c.decodeIfPresent(Bool.self, forKey: .isCollapsed)) ?? false
        self.init(id: rawId, name: rawName, path: rawPath, maxDepth: rawDepth, isCollapsed: rawCollapsed)
    }
}

public struct AppSettings: Hashable, Codable, Sendable {
    public var theme: String
    public var accentColor: String?
    public var surfaceOpacity: Double
    public var backdropEffect: BackdropEffect
    public var translucentChrome: Bool
    public var ambientEffect: AmbientEffect
    public var ambientEffectIntensity: Double
    public var monoFontSize: Double
    public var workspacePath: String
    public var workspaceFolders: [WorkspaceFolder]
    public var commitLimit: Int
    public var autoLoadPrsAndWorktrees: Bool
    public var autoFetchMinutes: Int
    public var defaultPullRebase: Bool
    public var defaultDiffMode: DiffViewMode
    public var preferredTerminal: PreferredTerminal
    public var sidebarCollapsed: Bool
    public var liveFollowEnabled: Bool
    public var graphScope: GraphScope
    public var zoomOrbit: ZoomOrbit
    public var inspectorVisible: Bool
    public var lastProjectRoot: String?
    public var projectAppearances: [String: ProjectAppearanceOverride]

    public init(
        theme: String = "gcosmos-obsidian",
        accentColor: String? = nil,
        surfaceOpacity: Double = 1.0,
        backdropEffect: BackdropEffect = .none,
        translucentChrome: Bool = false,
        ambientEffect: AmbientEffect = .none,
        ambientEffectIntensity: Double = 0.55,
        monoFontSize: Double = 12,
        workspacePath: String = AppSettings.defaultWorkspacePath(),
        workspaceFolders: [WorkspaceFolder]? = nil,
        commitLimit: Int = 300,
        autoLoadPrsAndWorktrees: Bool = true,
        autoFetchMinutes: Int = 0,
        defaultPullRebase: Bool = false,
        defaultDiffMode: DiffViewMode = .unified,
        preferredTerminal: PreferredTerminal = .tcosmos,
        sidebarCollapsed: Bool = false,
        liveFollowEnabled: Bool = true,
        graphScope: GraphScope = .local,
        zoomOrbit: ZoomOrbit = .standard,
        inspectorVisible: Bool = true,
        lastProjectRoot: String? = nil,
        projectAppearances: [String: ProjectAppearanceOverride] = [:]
    ) {
        self.theme = theme
        self.accentColor = accentColor
        self.surfaceOpacity = surfaceOpacity
        self.backdropEffect = backdropEffect
        self.translucentChrome = translucentChrome
        self.ambientEffect = ambientEffect
        self.ambientEffectIntensity = ambientEffectIntensity
        self.monoFontSize = monoFontSize
        self.workspacePath = workspacePath
        if let folders = workspaceFolders, !folders.isEmpty {
            self.workspaceFolders = folders
        } else {
            self.workspaceFolders = [WorkspaceFolder(id: "default", path: workspacePath, maxDepth: 3)]
        }
        self.commitLimit = commitLimit
        self.autoLoadPrsAndWorktrees = autoLoadPrsAndWorktrees
        self.autoFetchMinutes = autoFetchMinutes
        self.defaultPullRebase = defaultPullRebase
        self.defaultDiffMode = defaultDiffMode
        self.preferredTerminal = preferredTerminal
        self.sidebarCollapsed = sidebarCollapsed
        self.liveFollowEnabled = liveFollowEnabled
        self.graphScope = graphScope
        self.zoomOrbit = zoomOrbit
        self.inspectorVisible = inspectorVisible
        self.lastProjectRoot = lastProjectRoot
        self.projectAppearances = projectAppearances
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = AppSettings()
        self.theme = (try? c.decodeIfPresent(String.self, forKey: .theme)) ?? def.theme
        self.accentColor = (try? c.decodeIfPresent(String.self, forKey: .accentColor)) ?? nil
        self.surfaceOpacity = (try? c.decodeIfPresent(Double.self, forKey: .surfaceOpacity)) ?? def.surfaceOpacity
        self.backdropEffect = (try? c.decodeIfPresent(BackdropEffect.self, forKey: .backdropEffect)) ?? def.backdropEffect
        self.translucentChrome = (try? c.decodeIfPresent(Bool.self, forKey: .translucentChrome)) ?? def.translucentChrome
        self.ambientEffect = (try? c.decodeIfPresent(AmbientEffect.self, forKey: .ambientEffect)) ?? def.ambientEffect
        self.ambientEffectIntensity = (try? c.decodeIfPresent(Double.self, forKey: .ambientEffectIntensity)) ?? def.ambientEffectIntensity
        self.monoFontSize = (try? c.decodeIfPresent(Double.self, forKey: .monoFontSize)) ?? def.monoFontSize
        let wsPath = (try? c.decodeIfPresent(String.self, forKey: .workspacePath)) ?? def.workspacePath
        self.workspacePath = wsPath
        let decodedFolders = (try? c.decodeIfPresent([WorkspaceFolder].self, forKey: .workspaceFolders)) ?? []
        self.workspaceFolders = decodedFolders.isEmpty
            ? [WorkspaceFolder(id: "default", path: wsPath, maxDepth: 3)]
            : decodedFolders
        self.commitLimit = (try? c.decodeIfPresent(Int.self, forKey: .commitLimit)) ?? def.commitLimit
        self.autoLoadPrsAndWorktrees = (try? c.decodeIfPresent(Bool.self, forKey: .autoLoadPrsAndWorktrees)) ?? def.autoLoadPrsAndWorktrees
        self.autoFetchMinutes = (try? c.decodeIfPresent(Int.self, forKey: .autoFetchMinutes)) ?? def.autoFetchMinutes
        self.defaultPullRebase = (try? c.decodeIfPresent(Bool.self, forKey: .defaultPullRebase)) ?? def.defaultPullRebase
        self.defaultDiffMode = (try? c.decodeIfPresent(DiffViewMode.self, forKey: .defaultDiffMode)) ?? def.defaultDiffMode
        self.preferredTerminal = (try? c.decodeIfPresent(PreferredTerminal.self, forKey: .preferredTerminal)) ?? def.preferredTerminal
        self.sidebarCollapsed = (try? c.decodeIfPresent(Bool.self, forKey: .sidebarCollapsed)) ?? def.sidebarCollapsed
        self.liveFollowEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .liveFollowEnabled)) ?? def.liveFollowEnabled
        if let rawScope = try? c.decodeIfPresent(String.self, forKey: .graphScope) {
            self.graphScope = GraphScope.allCases.first { $0.rawValue.caseInsensitiveCompare(rawScope) == .orderedSame } ?? def.graphScope
        } else {
            self.graphScope = def.graphScope
        }
        if let rawOrbit = try? c.decodeIfPresent(String.self, forKey: .zoomOrbit) {
            self.zoomOrbit = ZoomOrbit.allCases.first { $0.rawValue.caseInsensitiveCompare(rawOrbit) == .orderedSame } ?? def.zoomOrbit
        } else {
            self.zoomOrbit = def.zoomOrbit
        }
        self.inspectorVisible = (try? c.decodeIfPresent(Bool.self, forKey: .inspectorVisible)) ?? def.inspectorVisible
        self.lastProjectRoot = (try? c.decodeIfPresent(String.self, forKey: .lastProjectRoot)) ?? nil
        self.projectAppearances = (try? c.decodeIfPresent([String: ProjectAppearanceOverride].self, forKey: .projectAppearances)) ?? [:]
    }

    public static func defaultWorkspacePath() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let personal = "\(home)/personal"
        if FileManager.default.fileExists(atPath: personal) {
            return personal
        }
        let dev = "\(home)/Developer"
        if FileManager.default.fileExists(atPath: dev) {
            return dev
        }
        return FileManager.default.currentDirectoryPath
    }
}

public enum ProjectTabRef: Hashable, Codable, Sendable {
    case main
    case worktree(path: String)
    case pr(number: UInt64)
}

public enum ObservatoryTab: String, CaseIterable, Identifiable, Sendable {
    case live = "Live"
    case history = "History"
    case constellation = "Constellation"
    case staging = "Staging"
    case conflicts = "Conflicts"
    case rebase = "Rebase"
    case orbit = "Orbit"
    case explore = "Explore"

    public var id: String { rawValue }
}

public enum GraphScope: String, CaseIterable, Identifiable, Codable, Sendable {
    case current = "Current"
    case local = "Local"
    case all = "All"

    public var id: String { rawValue }
}

public enum LiveEventKind: String, Sendable {
    case worktreeCreated
    case filesChanged
    case commitLanded
    case branchSwitched
    case prUpdated
}

public struct LiveActivityEvent: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let kind: LiveEventKind
    public let projectRoot: String
    public let projectName: String
    public let worktreeLabel: String
    public let worktreePath: String
    public let isMain: Bool
    public let summary: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        kind: LiveEventKind,
        projectRoot: String = "",
        projectName: String = "",
        worktreeLabel: String,
        worktreePath: String,
        isMain: Bool,
        summary: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.projectRoot = projectRoot
        self.projectName = projectName
        self.worktreeLabel = worktreeLabel
        self.worktreePath = worktreePath
        self.isMain = isMain
        self.summary = summary
    }
}

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case appearance = "Appearance & Modes"
    case projects = "Project Themes"
    case git = "Git & Workspace"

    public var id: String { rawValue }
}

public enum LiveSummaryMode: String, CaseIterable, Sendable {
    case overall = "Overall"
    case perCommit = "Per Commit"
}

public enum ToastKind: String, Sendable {
    case success
    case error
    case info
}

public struct ToastMessage: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let kind: ToastKind
    public let message: String

    public init(kind: ToastKind, message: String) {
        self.kind = kind
        self.message = message
    }
}

public struct RepoObservatoryPayload: Sendable {
    public let summary: RepoSummary
    public let layout: GraphLayout
    public let macroCapsules: [MacroCapsule]
    public let workingTree: [WorkingTreeFile]
    public let stashes: [StashEntry]
    public let lanes: [StagingLane]
    public let snapshots: [SnapshotEntry]
    public let activeOperation: ActiveOperation
    public let conflictedFiles: [String]
    public let commandEvents: [GitCommandEvent]
}
