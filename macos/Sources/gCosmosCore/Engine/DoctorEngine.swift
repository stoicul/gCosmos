import Foundation

public enum DoctorEngine {
    public static func runDoctor(repoPath: String?) -> DoctorReport {
        let runner = GitProcessRunner.shared
        let cwd: URL
        if let p = repoPath, FileManager.default.fileExists(atPath: p) {
            cwd = URL(fileURLWithPath: p)
        } else {
            cwd = FileManager.default.homeDirectoryForCurrentUser
        }

        var checks: [DoctorCheck] = []
        var gitPath: String?
        var gitVersion: String?
        var supportsMergeTree = false
        var supportsUpdateRefs = false

        if let whichRes = try? runner.runProgram("which", cwd: cwd, args: ["git"]), whichRes.succeeded {
            gitPath = whichRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let verRes = try? runner.runGit(cwd: cwd, args: ["--version"]), verRes.succeeded {
            let rawVer = verRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            gitVersion = rawVer
            let (major, minor) = parseGitVersion(rawVer)
            supportsMergeTree = (major > 2) || (major == 2 && minor >= 38)
            supportsUpdateRefs = supportsMergeTree

            checks.append(DoctorCheck(
                id: "git-version",
                title: "Git Binary & Modern Features",
                severity: supportsMergeTree ? .ok : .warn,
                summary: rawVer,
                detail: "merge-tree --write-tree: \(supportsMergeTree ? "supported" : "unavailable (< 2.38)") · rebase --update-refs: \(supportsUpdateRefs ? "supported" : "unavailable (< 2.38)")",
                suggestion: supportsMergeTree ? nil : "Upgrade Git to >= 2.38 (`brew install git`) to enable Live Dry-Run Ghost Previews and `--update-refs`."
            ))
        } else {
            checks.append(DoctorCheck(
                id: "git-version",
                title: "Git Binary & Modern Features",
                severity: .error,
                summary: "Git executable not found in PATH",
                detail: "Unable to invoke `git --version`.",
                suggestion: "Install Xcode Command Line Tools (`xcode-select --install`) or Homebrew Git (`brew install git`)."
            ))
        }

        let userName = runner.readGitConfigValue(cwd: cwd, key: "user.name")
        let userEmail = runner.readGitConfigValue(cwd: cwd, key: "user.email")
        if let name = userName, let email = userEmail {
            checks.append(DoctorCheck(
                id: "git-identity",
                title: "Author Identity",
                severity: .ok,
                summary: "\(name) <\(email)>",
                detail: "Git author name and email are configured.",
                suggestion: nil
            ))
        } else {
            checks.append(DoctorCheck(
                id: "git-identity",
                title: "Author Identity",
                severity: .warn,
                summary: "Missing user.name or user.email",
                detail: "user.name=\(userName ?? "nil"), user.email=\(userEmail ?? "nil")",
                suggestion: "Configure `git config --global user.name` and `user.email` before committing."
            ))
        }

        let autocrlf = runner.readGitConfigValue(cwd: cwd, key: "core.autocrlf") ?? "unset"
        checks.append(DoctorCheck(
            id: "line-endings",
            title: "Line Ending Policy (core.autocrlf)",
            severity: .info,
            summary: "core.autocrlf = \(autocrlf)",
            detail: "Ensure `.gitattributes` defines explicit EOL rules so cross-OS diffs stay clean.",
            suggestion: nil
        ))

        let gpgsign = runner.readGitConfigValue(cwd: cwd, key: "commit.gpgsign") ?? "false"
        let gpgFormat = runner.readGitConfigValue(cwd: cwd, key: "gpg.format") ?? "openpgp"
        checks.append(DoctorCheck(
            id: "commit-signing",
            title: "Commit Signing",
            severity: .info,
            summary: "commit.gpgsign = \(gpgsign) (format: \(gpgFormat))",
            detail: "gCosmos delegates signing directly to your configured Git binary, SSH agent, or GPG keychain.",
            suggestion: nil
        ))

        let forgeClis = detectForgeClis(cwd: cwd)
        let cliSummary = forgeClis.map { f in
            f.installed ? "\(f.name): installed (\(f.authenticated ? "authenticated" : "not logged in"))" : "\(f.name): not found"
        }.joined(separator: " · ")
        checks.append(DoctorCheck(
            id: "forge-clis",
            title: "Forge CLI Auto-Reuse (gh / glab)",
            severity: .info,
            summary: cliSummary,
            detail: "When installed and authenticated, gCosmos reuses `gh` / `glab` sessions for Open PR Tabs and CI badges.",
            suggestion: nil
        ))

        if let repoPath {
            let repoURL = URL(fileURLWithPath: repoPath)
            do {
                let summary = try runner.readRepoSummary(repoURL: repoURL)
                checks.append(DoctorCheck(
                    id: "repo-health",
                    title: "Repository: \(summary.repoName)",
                    severity: summary.hasIndexLock ? .warn : .ok,
                    summary: summary.hasIndexLock
                        ? "Stale `.git/index.lock` detected"
                        : "Healthy · HEAD: \(summary.headRef ?? "detached") · \(summary.dirtyCount) dirty files",
                    detail: "Git dir: \(summary.gitDir)",
                    suggestion: summary.hasIndexLock
                        ? "Verify no `git` process is currently running before removing `.git/index.lock`."
                        : nil
                ))
            } catch {
                checks.append(DoctorCheck(
                    id: "repo-health",
                    title: "Repository Inspection",
                    severity: .error,
                    summary: "Unable to open \(repoPath)",
                    detail: error.localizedDescription,
                    suggestion: "Select a valid Git repository folder containing a `.git` directory."
                ))
            }
        }

        return DoctorReport(
            gitPath: gitPath,
            gitVersion: gitVersion,
            supportsMergeTree: supportsMergeTree,
            supportsUpdateRefs: supportsUpdateRefs,
            forgeClis: forgeClis,
            checks: checks
        )
    }

    private static func parseGitVersion(_ raw: String) -> (Int, Int) {
        let tokens = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        for tok in tokens {
            let parts = tok.split(separator: ".").compactMap { Int($0.filter(\.isNumber)) }
            if parts.count >= 2 {
                return (parts[0], parts[1])
            }
        }
        return (0, 0)
    }

    private static func detectForgeClis(cwd: URL) -> [ForgeCliStatus] {
        let runner = GitProcessRunner.shared
        var statuses: [ForgeCliStatus] = []

        if let ghVer = try? runner.runProgram("gh", cwd: cwd, args: ["--version"], timeoutSeconds: 3), ghVer.succeeded {
            let firstLine = ghVer.stdout.split(separator: "\n").first.map(String.init)
            let auth = (try? runner.runProgram("gh", cwd: cwd, args: ["auth", "status"], timeoutSeconds: 4))?.succeeded ?? false
            statuses.append(ForgeCliStatus(name: "gh", installed: true, version: firstLine, authenticated: auth, accountHint: nil))
        } else {
            statuses.append(ForgeCliStatus(name: "gh", installed: false, version: nil, authenticated: false, accountHint: nil))
        }

        if let glabVer = try? runner.runProgram("glab", cwd: cwd, args: ["--version"], timeoutSeconds: 3), glabVer.succeeded {
            let firstLine = glabVer.stdout.split(separator: "\n").first.map(String.init)
            let auth = (try? runner.runProgram("glab", cwd: cwd, args: ["auth", "status"], timeoutSeconds: 4))?.succeeded ?? false
            statuses.append(ForgeCliStatus(name: "glab", installed: true, version: firstLine, authenticated: auth, accountHint: nil))
        } else {
            statuses.append(ForgeCliStatus(name: "glab", installed: false, version: nil, authenticated: false, accountHint: nil))
        }

        return statuses
    }
}
