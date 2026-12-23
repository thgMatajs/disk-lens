import Foundation

public struct PullRequest: Codable, Sendable, Equatable {
    public let number: Int
    public let state: String
    public let url: String
}

public struct Worktree: Identifiable, Sendable, Equatable {
    public enum Status: String, Sendable, CaseIterable {
        case ready = "Pronta para remover"
        case review = "Revisar"
        case blocked = "Tem trabalho pendente"
        case main = "Clone principal"
        case missing = "Pasta ausente"
    }

    public let path: String
    public let gitDirectory: String
    public let isMain: Bool
    public var branch: String?
    public var isLocked = false
    public var isMissing = false
    public var size: Int64 = 0
    public var changes: [String] = []
    public var unpushed = 0
    /// Ignored files a removal would destroy and a build would not recreate, such as ".env".
    public var privateFiles: [String] = []
    public var lastCommit: Date?
    public var pullRequest: PullRequest?
    public var failure: String?

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    public var repositoryName: String {
        let folder = (gitDirectory as NSString).lastPathComponent == ".git" ? (gitDirectory as NSString).deletingLastPathComponent : gitDirectory
        return (folder as NSString).lastPathComponent
    }

    public var status: Status {
        if isMissing { return .missing }
        if isMain { return .main }
        if failure != nil || isLocked || !changes.isEmpty || unpushed > 0 { return .blocked }
        if pullRequest?.state == "MERGED", privateFiles.isEmpty { return .ready }
        return .review
    }

    public var reason: String {
        if isMissing { return "O git ainda registra esta worktree, mas a pasta não existe" }
        if isMain { return "É o clone, não uma worktree" }
        if let failure { return "O git não respondeu: \(failure)" }
        if isLocked { return "Travada pelo git (locked)" }
        if !changes.isEmpty { return changes.count == 1 ? "1 alteração não commitada" : "\(changes.count) alterações não commitadas" }
        if unpushed > 0 { return unpushed == 1 ? "1 commit sem push" : "\(unpushed) commits sem push" }
        if !privateFiles.isEmpty { return "Limpa, mas tem arquivos locais: \(privateFiles.prefix(3).joined(separator: ", "))" }
        switch pullRequest?.state {
        case "MERGED": return "Limpa e com PR #\(pullRequest!.number) mergeado"
        case "OPEN": return "Limpa, mas o PR #\(pullRequest!.number) está aberto"
        case "CLOSED": return "Limpa; PR #\(pullRequest!.number) fechado sem merge"
        default: return "Limpa e sem commit pendente de push"
        }
    }
}

public enum GitInspector {
    /// Repository config is untrusted here: these overrides stop it from running programs or hiding files during a read.
    private static let safeOptions = [
        "core.fsmonitor=false", "core.hooksPath=/dev/null", "log.showSignature=false", "status.showUntrackedFiles=normal", "core.quotePath=false",
    ].flatMap { ["-c", $0] }
    /// No read may reach the network, not even to fetch an object missing from a partial clone.
    private static let safeEnvironment = [
        "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1", "GIT_ALLOW_PROTOCOL": "none",
    ]
    /// Embedded repositories are left out because git would read them under their own config; the cleaner checks each one by itself.
    private static let statusArguments = ["status", "--porcelain", "--ignore-submodules=all"]
    private static let regenerated = [
        "node_modules", "build", ".gradle", ".kotlin", ".angular", ".jest-cache", ".next", "dist", "pods", "deriveddata",
        ".build", ".swiftpm", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".ds_store", "target", ".venv",
        "venv", "coverage", ".coverage", "xcuserdata", ".idea", ".cxx", "mem.db", "local.properties",
    ]

    public static func git(_ path: String, _ arguments: [String], timeout: TimeInterval = 60) -> ShellResult {
        Shell.run("/usr/bin/git", safeOptions + ["-C", path] + arguments, environment: safeEnvironment, timeout: timeout)
    }

    /// Whether the repository's own config names content filters: programs that git runs to compare files, and that no option turns off.
    private static func definesPrograms(_ path: String) -> Bool {
        let filters = git(path, ["config", "--show-scope", "--name-only", "--get-regexp", #"^(filter|lfs\.extension)\..*\.(clean|smudge|process)$"#])
        let hasNoMatch = filters.status == 1
        if hasNoMatch { return false }
        guard filters.succeeded else { return true }
        return filters.output.split(separator: "\n").contains { $0.hasPrefix("local") || $0.hasPrefix("worktree") }
    }

    /// Some caches keep an empty ".git" file only to be ignored by other tools; a real one says where its repository is.
    private static func isPlaceholder(_ path: String) -> Bool {
        guard let link = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
        return !link.hasPrefix("gitdir:")
    }

    /// Every repository at or below a path, read from the disk now; nil when some folder could not be read.
    static func repositories(inside path: String) -> [String]? {
        var roots: [UnsafeMutablePointer<CChar>?] = [strdup(path), nil]
        defer { free(roots[0]) }
        guard let walk = fts_open(&roots, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return nil }
        defer { fts_close(walk) }
        var found: [String] = []
        while let entry = fts_read(walk) {
            switch Int32(entry.pointee.fts_info) {
            case FTS_DNR, FTS_ERR, FTS_NS:
                if entry.pointee.fts_errno != ENOENT { return nil }
            case FTS_DP:
                continue
            default:
                guard entry.pointee.fts_namelen == 4 else { continue }
                let current = String(cString: entry.pointee.fts_path) as NSString
                guard current.lastPathComponent.lowercased() == ".git", !isPlaceholder(current as String) else { continue }
                found.append(current.deletingLastPathComponent)
                fts_set(walk, entry, FTS_SKIP)
            }
        }
        return found
    }

    public static func worktrees(of repositories: [String], tree: DirNode?) -> [Worktree] {
        let mains = repositories.filter { repository in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: repository + "/.git", isDirectory: &isDirectory) && isDirectory.boolValue
        }
        let listed = mains.parallelMap { repository -> [Worktree] in
            let result = git(repository, ["worktree", "list", "--porcelain"])
            return result.succeeded ? parseList(result.output, gitDirectory: repository + "/.git") : []
        }.flatMap { $0 }
        var seen = Set<String>()
        return listed.filter { seen.insert($0.path).inserted }.parallelMap { inspect($0, tree: tree) }
    }

    static func parseList(_ output: String, gitDirectory: String) -> [Worktree] {
        output.components(separatedBy: "\n\n").enumerated().compactMap { index, block in
            var fields: [String: String] = [:]
            for line in block.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1)
                fields[String(parts[0])] = parts.count > 1 ? String(parts[1]) : ""
            }
            guard let path = fields["worktree"] else { return nil }
            var worktree = Worktree(path: SafetyPolicy.canonical(path), gitDirectory: gitDirectory, isMain: index == 0)
            worktree.branch = fields["branch"]?.replacingOccurrences(of: "refs/heads/", with: "")
            worktree.isLocked = fields["locked"] != nil
            return worktree
        }
    }

    public static func inspect(_ worktree: Worktree, tree: DirNode?) -> Worktree {
        var result = worktree
        result.isMissing = !FileManager.default.fileExists(atPath: worktree.path)
        guard !result.isMissing else { return result }
        result.size = tree?.node(at: worktree.path)?.total ?? 0
        guard !definesPrograms(worktree.path) else {
            result.failure = "o repositório define filtros próprios"
            return result
        }
        let status = git(worktree.path, statusArguments + ["--ignored"])
        guard status.succeeded else {
            result.failure = status.error.split(separator: "\n").first.map(String.init) ?? "erro \(status.status)"
            return result
        }
        let lines = status.output.split(separator: "\n").map(String.init)
        result.changes = lines.filter { !$0.hasPrefix("!!") }
        result.privateFiles = lines.filter { $0.hasPrefix("!!") }.map { String($0.dropFirst(3)) }.filter { !isRegenerated($0) }
        let unpushed = git(worktree.path, ["rev-list", "--count", "HEAD", "--not", "--remotes"])
        if let count = Int(unpushed.output.trimmingCharacters(in: .whitespacesAndNewlines)) {
            result.unpushed = count
        } else {
            result.failure = "não foi possível contar commits sem push"
        }
        let date = git(worktree.path, ["log", "-1", "--format=%ct"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        result.lastCommit = TimeInterval(date).map(Date.init(timeIntervalSince1970:))
        return result
    }

    static func isRegenerated(_ path: String) -> Bool {
        path.lowercased().split(separator: "/").contains { part in
            regenerated.contains { part == $0 || ($0 == "mem.db" && part.hasPrefix($0)) }
        }
    }

    /// Why deleting this repository would lose work; nil when everything in it is also on a remote.
    /// `folder` is what is being deleted: a worktree or submodule may only go together with the git data it belongs to.
    static func pendingWork(inRepository path: String, removing folder: String) -> String? {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: path + "/.git", isDirectory: &isDirectory)
        if !isDirectory.boolValue {
            let link = git(path, ["rev-parse", "--absolute-git-dir"])
            guard link.succeeded else { return "o git não respondeu" }
            let gitDirectory = SafetyPolicy.canonical(link.output.trimmingCharacters(in: .whitespacesAndNewlines))
            guard SafetyPolicy.isInside(gitDirectory, folder) else { return "é uma worktree: remova pela aba Worktrees" }
        }
        if definesPrograms(path) { return "define filtros próprios, e conferi-lo executaria programas dele" }
        let status = git(path, statusArguments)
        guard status.succeeded else { return "o git não respondeu" }
        if !status.output.isEmpty { return "tem alterações não commitadas" }
        let onBranches = git(path, ["log", "--format=%h", "-1", "--branches", "--not", "--remotes"])
        let onHead = git(path, ["log", "--format=%h", "-1", "HEAD", "--not", "--remotes", "--tags"])
        let stashes = git(path, ["stash", "list"])
        let worktrees = git(path, ["worktree", "list", "--porcelain"])
        guard [onBranches, onHead, stashes, worktrees].allSatisfy(\.succeeded) else { return "o git não respondeu" }
        if !onBranches.output.isEmpty || !onHead.output.isEmpty { return "tem commits sem push" }
        if !stashes.output.isEmpty { return "tem stash guardado" }
        if parseList(worktrees.output, gitDirectory: path + "/.git").count > 1 { return "outras worktrees dependem dele" }
        return nil
    }

    /// Paths, among the given ones, that git ignores and tracks nothing inside.
    public static func disposable(_ paths: [String], inRepository repository: String) -> Set<String> {
        guard !paths.isEmpty else { return [] }
        let ignored = git(repository, ["check-ignore", "--"] + paths).output.split(separator: "\n").map(String.init)
        return Set(ignored.filter {
            let tracked = git(repository, ["ls-files", "--", $0])
            return tracked.succeeded && tracked.output.isEmpty
        })
    }

    /// Asks GitHub, through the user's own `gh` login, for the pull request of each branch.
    public static func withPullRequests(_ worktrees: [Worktree]) -> [Worktree] {
        guard let gh = Shell.firstExisting(["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]) else { return worktrees }
        return worktrees.parallelMap { worktree in
            guard !worktree.isMain, !worktree.isMissing, let branch = worktree.branch,
                  let slug = githubSlug(git(worktree.path, ["remote", "get-url", "origin"]).output)
            else { return worktree }
            let result = Shell.run(gh, ["pr", "list", "-R", slug, "--head", branch, "--state", "all", "--limit", "5", "--json", "number,state,url"], timeout: 30)
            var updated = worktree
            let found = (try? JSONDecoder().decode([PullRequest].self, from: Data(result.output.utf8))) ?? []
            updated.pullRequest = found.first { $0.state == "OPEN" } ?? found.first { $0.state == "MERGED" } ?? found.first
            return updated
        }
    }

    static func githubSlug(_ remote: String) -> String? {
        let trimmed = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = trimmed.firstMatch(of: #/github\.com[:/]([\w.-]+)/([\w.-]+?)(\.git)?$/#) else { return nil }
        return "\(match.1)/\(match.2)"
    }
}
