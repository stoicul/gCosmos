import Foundation

struct CommitItem: Identifiable, Hashable {
    let oid: String
    let shortOid: String
    let parents: [String]
    let authorName: String
    let timestamp: Int64
    let summary: String
    let refs: [String]

    var id: String { oid }
}

struct WorkingFileItem: Identifiable, Hashable {
    let path: String
    let status: String
    let staged: Bool

    var id: String { "\(staged)-\(path)" }
}

struct WorktreeItem: Identifiable, Hashable {
    let path: String
    let branch: String
    let headOid: String

    var id: String { path }
}

struct CommandLogItem: Identifiable {
    let id = UUID()
    let command: String
    let durationMs: Int
    let exitCode: Int32
    let outputPreview: String
}

enum ObservatoryTab: String, CaseIterable, Identifiable {
    case constellation = "Constellation"
    case staging = "Staging"
    case worktrees = "Worktrees"
    case doctor = "Doctor"

    var id: String { rawValue }
}
