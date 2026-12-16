import Foundation

final class GitProcessRunner {
    static let shared = GitProcessRunner()

    private init() {}

    func runGit(cwd: URL, args: [String]) -> (exitCode: Int32, stdout: String, stderr: String, durationMs: Int) {
        let start = Date()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git"] + args
        process.currentDirectoryURL = cwd

        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let durationMs = Int(Date().timeIntervalSince(start) * 1000)
            let stdout = String(data: outData, encoding: .utf8) ?? ""
            let stderr = String(data: errData, encoding: .utf8) ?? ""
            return (process.terminationStatus, stdout, stderr, durationMs)
        } catch {
            return (-1, "", error.localizedDescription, 0)
        }
    }

    func loadCommits(repoURL: URL, limit: Int = 200) -> ([CommitItem], CommandLogItem) {
        let res = runGit(
            cwd: repoURL,
            args: ["log", "-n\(limit)", "--decorate=short", "--format=%H\t%h\t%P\t%an\t%at\t%D\t%s"]
        )
        let commits: [CommitItem] = res.stdout
            .split(separator: "\n")
            .compactMap { line in
                let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard cols.count >= 7 else { return nil }
                let parents = cols[2].split(separator: " ").map(String.init)
                let refs = cols[5]
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                return CommitItem(
                    oid: cols[0],
                    shortOid: cols[1],
                    parents: parents,
                    authorName: cols[3],
                    timestamp: Int64(cols[4]) ?? 0,
                    summary: cols[6],
                    refs: refs
                )
            }
        let log = CommandLogItem(
            command: "git log -n\(limit)",
            durationMs: res.durationMs,
            exitCode: res.exitCode,
            outputPreview: "Loaded \(commits.count) commits"
        )
        return (commits, log)
    }

    func loadStatus(repoURL: URL) -> ([WorkingFileItem], CommandLogItem) {
        let res = runGit(cwd: repoURL, args: ["status", "--porcelain"])
        var items: [WorkingFileItem] = []
        for line in res.stdout.split(separator: "\n") where line.count >= 4 {
            let chars = Array(line)
            let x = chars[0]
            let y = chars[1]
            let path = String(chars[3...]).trimmingCharacters(in: .whitespaces)
            if x == "?" && y == "?" {
                items.append(WorkingFileItem(path: path, status: "untracked", staged: false))
                continue
            }
            if x != " " {
                items.append(WorkingFileItem(path: path, status: String(x), staged: true))
            }
            if y != " " {
                items.append(WorkingFileItem(path: path, status: String(y), staged: false))
            }
        }
        let log = CommandLogItem(
            command: "git status --porcelain",
            durationMs: res.durationMs,
            exitCode: res.exitCode,
            outputPreview: "\(items.count) working tree entries"
        )
        return (items, log)
    }

    func dryRunMergeTree(repoURL: URL, baseRef: String, headRef: String) -> (String, CommandLogItem) {
        let res = runGit(cwd: repoURL, args: ["merge-tree", "--write-tree", "--name-only", baseRef, headRef])
        let summary: String
        if res.exitCode == 0 {
            let tree = res.stdout.split(separator: "\n").first.map(String.init) ?? ""
            summary = "Clean merge (\(res.durationMs)ms) · tree \(tree.prefix(10))"
        } else if res.exitCode == 1 {
            let files = res.stdout.split(separator: "\n").dropFirst().prefix(5).joined(separator: ", ")
            summary = "Conflicts detected: \(files)"
        } else {
            summary = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let log = CommandLogItem(
            command: "git merge-tree --write-tree \(baseRef) \(headRef)",
            durationMs: res.durationMs,
            exitCode: res.exitCode,
            outputPreview: summary
        )
        return (summary, log)
    }

    func loadWorktrees(repoURL: URL) -> [WorktreeItem] {
        let res = runGit(cwd: repoURL, args: ["worktree", "list", "--porcelain"])
        var items: [WorktreeItem] = []
        var curPath = ""
        var curHead = ""
        var curBranch = "detached"

        for line in res.stdout.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = String(line).trimmingCharacters(in: .whitespaces)
            if s.isEmpty {
                if !curPath.isEmpty {
                    items.append(WorktreeItem(path: curPath, branch: curBranch, headOid: curHead))
                    curPath = ""
                    curHead = ""
                    curBranch = "detached"
                }
            } else if s.hasPrefix("worktree ") {
                curPath = String(s.dropFirst("worktree ".count))
            } else if s.hasPrefix("HEAD ") {
                curHead = String(s.dropFirst("HEAD ".count))
            } else if s.hasPrefix("branch ") {
                curBranch = String(s.dropFirst("branch ".count)).replacingOccurrences(of: "refs/heads/", with: "")
            }
        }
        return items
    }
}
