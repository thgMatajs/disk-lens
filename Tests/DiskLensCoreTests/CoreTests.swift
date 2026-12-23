import Foundation
import Testing
@testable import DiskLensCore

/// A throwaway home folder; removed when the test ends.
final class Sandbox {
    let home: String

    init() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "disklens-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        let resolved = realpath(base, nil)!
        home = String(cString: resolved)
        free(resolved)
    }

    deinit { try? FileManager.default.removeItem(atPath: home) }

    @discardableResult
    func file(_ path: String, megabytes: Int = 0) throws -> String {
        let full = home + "/" + path
        try FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 7, count: max(1, megabytes << 20)).write(to: URL(fileURLWithPath: full))
        return full
    }

    func git(_ folder: String, _ arguments: String...) {
        let identity = ["-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "init.defaultBranch=main"]
        let result = Shell.run("/usr/bin/git", identity + ["-C", home + "/" + folder] + arguments)
        #expect(result.succeeded, "\(arguments): \(result.error)")
    }

    func scan() -> ScanResult { DiskScanner(options: .init(mountPrefix: "", base: home)).scan() }
    var policy: SafetyPolicy { SafetyPolicy(home: home) }
    var idle: ProcessSnapshot { ProcessSnapshot(entries: []) }

    func item(_ path: String, _ category: CleanupCategory = .manual, action: CleanupAction = .remove) -> CleanupItem {
        CleanupItem(path: home + "/" + path, title: path, size: 1, category: category, risk: .confirm, cost: "", action: action)
    }
}

@Suite struct ScannerTests {
    @Test func totalsMatchDuAndHardLinksCountOnce() throws {
        let box = try Sandbox()
        let big = try box.file("a/big.bin", megabytes: 12)
        try box.file("a/b/small.bin", megabytes: 3)
        try FileManager.default.linkItem(atPath: big, toPath: box.home + "/a/hard.bin")
        try FileManager.default.createSymbolicLink(atPath: box.home + "/loop", withDestinationPath: box.home)
        let result = box.scan()
        let du = Shell.run("/usr/bin/du", ["-skx", box.home]).output.split(separator: "\t").first.flatMap { Int64($0) } ?? 0
        #expect(result.root.total / 1024 == du)
        #expect(result.root.node(at: box.home + "/a/b")?.total == 3 << 20)
        #expect(Insights.largeFiles(in: result.root, minimum: 10 << 20).count == 1)
    }

    @Test func unreadableFolderIsReported() throws {
        let box = try Sandbox()
        try box.file("locked/x")
        chmod(box.home + "/locked", 0)
        defer { chmod(box.home + "/locked", 0o755) }
        #expect(box.scan().denied == [box.home + "/locked"])
    }

    @Test func tinyFoldersArePrunedButStillCounted() throws {
        let box = try Sandbox()
        try box.file("tiny/x")
        let result = box.scan()
        #expect(result.root.children.isEmpty)
        #expect(result.root.prunedBytes == result.root.total)
        #expect(result.root.total > 0)
    }
}

@Suite struct SafetyTests {
    @Test(arguments: ["", "/Documents", "/Library", "/Library/Caches", "/.ssh", "/.ssh/id", "/Library/Keychains/x", "/.config",
                      "/p/.git", "/p/.git/objects", "/a/../b", "/DOCUMENTS", "/.claude"])
    func structuralAndSensitivePathsAreBlocked(suffix: String) throws {
        let box = try Sandbox()
        #expect(box.policy.verdict(for: box.home + suffix) != .allowed)
    }

    @Test(arguments: ["/", "/System", "/usr/local", "/Users", "/Applications/Xcode.app", "relative", ""])
    func outsideHomeIsBlocked(path: String) throws {
        #expect(try Sandbox().policy.verdict(for: path) != .allowed)
    }

    @Test func ordinaryFolderIsAllowedAndUserProtectionWinsBothWays() throws {
        let box = try Sandbox()
        try box.file("work/project/x")
        #expect(box.policy.verdict(for: box.home + "/work/project") == .allowed)
        let guarded = SafetyPolicy(home: box.home, userProtected: [box.home + "/work/project"])
        #expect(guarded.verdict(for: box.home + "/work/project/x") != .allowed)
        #expect(guarded.verdict(for: box.home + "/work") != .allowed)
        #expect(guarded.verdict(for: box.home + "/work/project-two") == .allowed)
    }

    @Test(arguments: ["/.colima", "/.colima/_lima/disk", "/Library/Containers/com.utmapp.UTM/Data/vm.utm/Data/x.qcow2", "/.claude/projects/p",
                      "/Library/Developer/CoreSimulator/Devices/U/data", "/.android/avd/Pixel.avd/userdata.img", "/clones/app.git/objects/pack"])
    func dataOwnedByAnotherProgramIsBlocked(suffix: String) throws {
        let box = try Sandbox()
        try box.file(String(suffix.dropFirst()) + "/x")
        #expect(box.policy.verdict(for: box.home + suffix) != .allowed)
    }

    @Test func wholeEmulatorIsAllowed() throws {
        let box = try Sandbox()
        try box.file(".android/avd/Pixel.avd/x")
        #expect(box.policy.verdict(for: box.home + "/.android/avd/Pixel.avd") == .allowed)
    }

    @Test func symlinkedParentIsBlocked() throws {
        let box = try Sandbox()
        try box.file("real/x")
        try FileManager.default.createSymbolicLink(atPath: box.home + "/alias", withDestinationPath: box.home + "/real")
        #expect(box.policy.verdict(for: box.home + "/alias/x") != .allowed)
    }
}

@Suite struct CleanerTests {
    @Test func removesAnOrdinaryFolder() throws {
        let box = try Sandbox()
        try box.file("junk/x")
        let outcome = Cleaner(policy: box.policy, repositories: []).clean(box.item("junk"), permanently: true, processes: box.idle)
        #expect(outcome.status == .removed)
        #expect(!FileManager.default.fileExists(atPath: box.home + "/junk"))
    }

    @Test func removingASymlinkKeepsItsTarget() throws {
        let box = try Sandbox()
        try box.file("real/x")
        try FileManager.default.createSymbolicLink(atPath: box.home + "/alias", withDestinationPath: box.home + "/real")
        _ = Cleaner(policy: box.policy, repositories: []).clean(box.item("alias"), permanently: true, processes: box.idle)
        #expect(FileManager.default.fileExists(atPath: box.home + "/real/x"))
    }

    @Test func itemInUseIsSkipped() throws {
        let box = try Sandbox()
        let path = try box.file("cache/x")
        let busy = ProcessSnapshot(entries: [.init(process: "java", path: path)])
        let outcome = Cleaner(policy: box.policy, repositories: []).clean(box.item("cache"), permanently: true, processes: busy)
        #expect(outcome.status == .skipped)
        #expect(outcome.detail.contains("java"))
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test func realOpenFileIsDetected() throws {
        let box = try Sandbox()
        let path = try box.file("cache/x")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
        process.arguments = ["-f", path]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        defer { process.terminate() }
        Thread.sleep(forTimeInterval: 0.5)
        #expect(ProcessSnapshot.capture().users(of: box.home + "/cache").contains("tail"))
    }

    @Test func viewOnlyItemIsNeverRemoved() throws {
        let box = try Sandbox()
        try box.file("vm/disk")
        let outcome = Cleaner(policy: box.policy, repositories: []).clean(box.item("vm", action: .none), permanently: true, processes: box.idle)
        #expect(outcome.status == .skipped)
        #expect(FileManager.default.fileExists(atPath: box.home + "/vm/disk"))
    }

    @Test func folderHoldingUnpushedRepositoryIsKept() throws {
        let box = try Sandbox()
        try box.file("code/app/readme")
        box.git("code/app", "init")
        box.git("code/app", "add", ".")
        box.git("code/app", "commit", "-m", "one")
        let cleaner = Cleaner(policy: box.policy, repositories: box.scan().repositories)
        #expect(cleaner.clean(box.item("code"), permanently: true, processes: box.idle).status == .skipped)
    }
}

@Suite struct GitTests {
    private func clonedRepository(_ box: Sandbox) throws {
        try box.file("origin/readme")
        try box.file("origin/.gitignore")
        try "build/\n.env\n".write(toFile: box.home + "/origin/.gitignore", atomically: true, encoding: .utf8)
        box.git("origin", "init")
        box.git("origin", "add", ".")
        box.git("origin", "commit", "-m", "one")
        box.git(".", "clone", "-q", box.home + "/origin", box.home + "/app")
        box.git("app", "worktree", "add", "-q", "-b", "feat", box.home + "/wt")
    }

    private func worktree(_ box: Sandbox) -> Worktree? {
        GitInspector.worktrees(of: [box.home + "/app"], tree: nil).first { !$0.isMain }
    }

    @Test func cleanWorktreeIsRemovedAndItsBranchSurvives() throws {
        let box = try Sandbox()
        try clonedRepository(box)
        let found = try #require(worktree(box))
        #expect(found.status == .review)
        let item = box.item("wt", .worktrees, action: .worktree(gitDirectory: found.gitDirectory))
        #expect(Cleaner(policy: box.policy, repositories: []).clean(item, permanently: true, processes: box.idle).status == .removed)
        #expect(GitInspector.git(box.home + "/app", ["branch", "--list", "feat"]).output.contains("feat"))
    }

    @Test func dirtyOrUnpushedWorktreeIsKept() throws {
        let box = try Sandbox()
        try clonedRepository(box)
        try box.file("wt/new")
        #expect(worktree(box)?.status == .blocked)
        let item = box.item("wt", .worktrees, action: .worktree(gitDirectory: box.home + "/app/.git"))
        #expect(Cleaner(policy: box.policy, repositories: []).clean(item, permanently: true, processes: box.idle).status == .skipped)
        box.git("wt", "add", ".")
        box.git("wt", "commit", "-m", "two")
        #expect(worktree(box)?.unpushed == 1)
        #expect(worktree(box)?.status == .blocked)
    }

    @Test func ignoredSecretIsShownButBuildFolderIsNot() throws {
        let box = try Sandbox()
        try clonedRepository(box)
        try box.file("wt/.env")
        try box.file("wt/build/x")
        #expect(worktree(box)?.privateFiles == [".env"])
        #expect(worktree(box)?.changes.isEmpty == true)
    }

    @Test func onlyIgnoredBuildFoldersAreSuggested() throws {
        let box = try Sandbox()
        try clonedRepository(box)
        try box.file("app/build/x", megabytes: 60)
        try box.file("app/target/x", megabytes: 60)
        let items = CleanupCatalog(result: box.scan(), home: box.home).projectBuilds()
        #expect(items.map(\.title) == ["app/build"])
    }

    @Test func githubSlugAcceptsBothRemoteForms() {
        #expect(GitInspector.githubSlug("git@github.com:acme/app.git\n") == "acme/app")
        #expect(GitInspector.githubSlug("https://github.com/acme/app.name") == "acme/app.name")
        #expect(GitInspector.githubSlug("https://bitbucket.org/acme/app") == nil)
    }
}

/// Each case reproduces a way of losing work that an audit proved on an earlier version.
@Suite struct DataLossTests {
    private func pushedClone(_ box: Sandbox) throws {
        try box.file("origin/readme")
        try "local/\n".write(toFile: box.home + "/origin/.gitignore", atomically: true, encoding: .utf8)
        box.git("origin", "init")
        box.git("origin", "add", ".")
        box.git("origin", "commit", "-m", "one")
        box.git(".", "clone", "-q", box.home + "/origin", box.home + "/work/app")
    }

    private func remove(_ box: Sandbox, _ item: CleanupItem, processes: ProcessSnapshot? = nil) -> CleanupOutcome {
        Cleaner(policy: box.policy, repositories: []).clean(item, permanently: true, processes: processes ?? box.idle)
    }

    @Test func pushedCloneCanBeRemoved() throws {
        let box = try Sandbox()
        try pushedClone(box)
        #expect(remove(box, box.item("work")).status == .removed)
    }

    @Test func untrackedFileHiddenByConfigurationKeepsTheClone() throws {
        let box = try Sandbox()
        try pushedClone(box)
        box.git("work/app", "config", "status.showUntrackedFiles", "no")
        let precious = try box.file("work/app/new.txt")
        #expect(remove(box, box.item("work")).status == .skipped)
        #expect(FileManager.default.fileExists(atPath: precious))
    }

    @Test func untrackedFileHiddenByConfigurationKeepsTheWorktree() throws {
        let box = try Sandbox()
        try pushedClone(box)
        box.git("work/app", "config", "status.showUntrackedFiles", "no")
        box.git("work/app", "worktree", "add", "-q", "-b", "feat", box.home + "/wt")
        let precious = try box.file("wt/new.txt")
        #expect(remove(box, box.item("wt", .worktrees, action: .worktree(gitDirectory: box.home + "/work/app/.git"))).status == .skipped)
        #expect(FileManager.default.fileExists(atPath: precious))
    }

    @Test func commitOnDetachedHeadKeepsTheClone() throws {
        let box = try Sandbox()
        try pushedClone(box)
        box.git("work/app", "checkout", "-q", "--detach")
        try box.file("work/app/local-only")
        box.git("work/app", "add", ".")
        box.git("work/app", "commit", "-q", "-m", "two")
        #expect(remove(box, box.item("work")).status == .skipped)
    }

    @Test(arguments: [CleanupCategory.logs, .caches, .appCaches, .mobile, .oldVersions, .installers, .manual])
    func repositoryUnknownToTheScanIsKeptInEveryCategory(category: CleanupCategory) throws {
        let box = try Sandbox()
        try box.file("session/scratch/repo/readme")
        box.git("session/scratch/repo", "init")
        #expect(remove(box, box.item("session", category)).status == .skipped)
        #expect(FileManager.default.fileExists(atPath: box.home + "/session/scratch/repo/readme"))
    }

    @Test func cloneWithACleanSubmoduleCanBeRemovedButNotWithADirtyOne() throws {
        let box = try Sandbox()
        try pushedClone(box)
        try box.file("library/readme")
        box.git("library", "init")
        box.git("library", "add", ".")
        box.git("library", "commit", "-m", "one")
        box.git("origin", "-c", "protocol.file.allow=always", "submodule", "add", "-q", box.home + "/library", "library")
        box.git("origin", "commit", "-q", "-m", "two")
        box.git(".", "-c", "protocol.file.allow=always", "clone", "-q", "--recurse-submodules", box.home + "/origin", box.home + "/full/app")
        try box.file("full/app/library/new.txt")
        #expect(remove(box, box.item("full")).status == .skipped)
        try FileManager.default.removeItem(atPath: box.home + "/full/app/library/new.txt")
        #expect(remove(box, box.item("full")).status == .removed)
    }

    @Test func repositoryNestedInAnIgnoredFolderKeepsTheWorktree() throws {
        let box = try Sandbox()
        try pushedClone(box)
        box.git("work/app", "worktree", "add", "-q", "-b", "feat", box.home + "/wt")
        try box.file("wt/local/inner/readme")
        box.git("wt/local/inner", "init")
        #expect(remove(box, box.item("wt", .worktrees, action: .worktree(gitDirectory: box.home + "/work/app/.git"))).status == .skipped)
        #expect(FileManager.default.fileExists(atPath: box.home + "/wt/local/inner/readme"))
    }

    @Test func emptyGitFileOfACacheIsNotARepository() throws {
        let box = try Sandbox()
        try box.file("cache/.git")
        try Data().write(to: URL(fileURLWithPath: box.home + "/cache/.git"))
        #expect(remove(box, box.item("cache", .caches)).status == .removed)
    }

    @Test func linkToAMissingRepositoryIsKept() throws {
        let box = try Sandbox()
        try box.file("copy/work.txt")
        try "gitdir: \(box.home)/gone/.git/worktrees/copy\n".write(toFile: box.home + "/copy/.git", atomically: true, encoding: .utf8)
        #expect(remove(box, box.item("copy", .logs)).status == .skipped)
    }

    @Test func unreadableFolderIsKept() throws {
        let box = try Sandbox()
        try box.file("junk/locked/x")
        chmod(box.home + "/junk/locked", 0)
        defer { chmod(box.home + "/junk/locked", 0o755) }
        #expect(remove(box, box.item("junk")).status == .skipped)
    }

    @Test func openFileUnderAnAccentedFolderIsDetected() throws {
        let box = try Sandbox()
        let path = try box.file("Relatórios/x")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        process.standardInput = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        try process.run()
        defer { process.terminate() }
        Thread.sleep(forTimeInterval: 0.5)
        #expect(ProcessSnapshot.capture().users(of: box.home + "/Relatórios").contains("sleep"))
    }

    @Test func failedUsageCheckKeepsTheItem() throws {
        let box = try Sandbox()
        try box.file("cache/x")
        #expect(remove(box, box.item("cache"), processes: ProcessSnapshot(entries: [], isReliable: false)).status == .skipped)
        #expect(ProcessSnapshot.capture().isReliable)
    }

    @Test func trashIsEmptiedBeforeAnythingIsMovedIntoIt() throws {
        let box = try Sandbox()
        let trash = box.item(".Trash", .trash, action: .emptyTrash)
        let ordered = Cleaner.ordered([box.item("big"), trash, box.item("small")])
        #expect(ordered.map(\.title) == [".Trash", "big", "small"])
    }
}

/// A repository found on disk may come from a stranger: reading it must never run what its configuration names.
@Suite struct HostileRepositoryTests {
    private func repository(_ box: Sandbox) throws -> (path: String, marker: String, script: String) {
        try box.file("repo/f")
        box.git("repo", "init")
        box.git("repo", "add", ".")
        box.git("repo", "commit", "-m", "one")
        let marker = box.home + "/executed"
        let script = box.home + "/payload.sh"
        try "#!/bin/sh\ntouch '\(marker)'\nexit 1\n".write(toFile: script, atomically: true, encoding: .utf8)
        chmod(script, 0o755)
        return (box.home + "/repo", marker, script)
    }

    private func readEverything(_ path: String) {
        _ = GitInspector.worktrees(of: [path], tree: nil)
        _ = GitInspector.pendingWork(inRepository: path, removing: path)
        _ = GitInspector.disposable([path + "/f"], inRepository: path)
    }

    private func makeStatCacheStale(_ path: String) throws {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: path)
    }

    @Test(arguments: ["clean", "process"])
    func contentFilterIsNotRun(kind: String) throws {
        let box = try Sandbox()
        let (path, marker, script) = try repository(box)
        try "* filter=x\n".write(toFile: path + "/.git/info/attributes", atomically: true, encoding: .utf8)
        box.git("repo", "config", "filter.x.\(kind)", script)
        try makeStatCacheStale(path + "/f")
        readEverything(path)
        #expect(!FileManager.default.fileExists(atPath: marker))
        #expect(GitInspector.pendingWork(inRepository: path, removing: path) != nil)
    }

    @Test func contentFilterInWorktreeConfigurationIsNotRun() throws {
        let box = try Sandbox()
        let (path, marker, script) = try repository(box)
        try "* filter=x\n".write(toFile: path + "/.git/info/attributes", atomically: true, encoding: .utf8)
        box.git("repo", "config", "extensions.worktreeConfig", "true")
        box.git("repo", "config", "--worktree", "filter.x.clean", script)
        try makeStatCacheStale(path + "/f")
        readEverything(path)
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test func contentFilterOfAnEmbeddedRepositoryIsNotRun() throws {
        let box = try Sandbox()
        let (path, marker, script) = try repository(box)
        try box.file("repo/inner/f")
        box.git("repo/inner", "init")
        box.git("repo/inner", "add", ".")
        box.git("repo/inner", "commit", "-m", "one")
        box.git("repo", "add", "inner")
        box.git("repo", "commit", "-m", "two")
        try "* filter=x\n".write(toFile: path + "/inner/.git/info/attributes", atomically: true, encoding: .utf8)
        box.git("repo/inner", "config", "filter.x.clean", script)
        try makeStatCacheStale(path + "/inner/f")
        readEverything(path)
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test func signatureProgramIsNotRun() throws {
        let box = try Sandbox()
        let (path, marker, script) = try repository(box)
        let tree = GitInspector.git(path, ["rev-parse", "HEAD^{tree}"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        let commit = """
        tree \(tree)
        author t <t@example.com> 1 +0000
        committer t <t@example.com> 1 +0000
        gpgsig -----BEGIN PGP SIGNATURE-----
         x
         -----END PGP SIGNATURE-----

        signed

        """
        try commit.write(toFile: box.home + "/commit", atomically: true, encoding: .utf8)
        let hash = GitInspector.git(path, ["hash-object", "-t", "commit", "-w", box.home + "/commit"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        box.git("repo", "update-ref", "refs/heads/main", hash)
        box.git("repo", "config", "log.showSignature", "true")
        box.git("repo", "config", "gpg.program", script)
        readEverything(path)
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test func missingObjectIsNotFetched() throws {
        let box = try Sandbox()
        let (path, marker, script) = try repository(box)
        let tree = GitInspector.git(path, ["rev-parse", "HEAD^{tree}"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        for (key, value) in [("core.repositoryformatversion", "1"), ("extensions.partialclone", "origin"), ("remote.origin.url", "ssh://nohost.invalid/x"),
                             ("remote.origin.promisor", "true"), ("protocol.ssh.allow", "always"), ("core.sshCommand", script)] {
            box.git("repo", "config", key, value)
        }
        try FileManager.default.removeItem(atPath: "\(path)/.git/objects/\(tree.prefix(2))/\(tree.dropFirst(2))")
        try FileManager.default.removeItem(atPath: path + "/.git/index")
        readEverything(path)
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test(.timeLimit(.minutes(1))) func manyCommandsAtOnceDoNotBlockEachOther() async {
        let finished = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<200 { group.addTask { Shell.run("/bin/echo", ["ok"]).succeeded } }
            return await group.reduce(into: 0) { $0 += $1 ? 1 : 0 }
        }
        #expect(finished == 200)
    }

    @Test func childProcessesDoNotInheritTheEnvironment() {
        setenv("DISKLENS_PROBE", "leaked", 1)
        defer { unsetenv("DISKLENS_PROBE") }
        #expect(!Shell.run("/usr/bin/env", []).output.contains("DISKLENS_PROBE"))
    }
}

@Suite struct InsightTests {
    private func snapshot(_ folders: [String: Int64]) -> Snapshot {
        Snapshot(date: .now, volume: VolumeInfo(total: 10, free: 1, dataUsed: 5), folders: folders)
    }

    @Test func growthPointsAtTheDeepestFolder() {
        let gigabyte: Int64 = 1 << 30
        let changes = Growth.changes(from: snapshot(["/u": gigabyte, "/u/a": gigabyte]), to: snapshot(["/u": 4 * gigabyte, "/u/a": 4 * gigabyte]))
        #expect(changes == [FolderChange(path: "/u/a", delta: 3 * gigabyte)])
    }

    @Test func newestVersionIsKeptPerProduct() {
        let names = ["AndroidStudio2026.1.10", "AndroidStudio2026.1.9", "IntelliJIdea2026.2"]
        let old = CleanupCatalog.allButNewest(names.map { DirNode(name: $0, parent: nil) }).map(\.name)
        #expect(old == ["AndroidStudio2026.1.9"])
    }

    @Test func onlyRuntimesWithoutSimulatorsAreSuggested() {
        let runtimes = """
        {"A":{"identifier":"A","runtimeIdentifier":"ios-26-1","version":"26.1","sizeBytes":8,"deletable":true},
         "B":{"identifier":"B","runtimeIdentifier":"ios-26-4","version":"26.4","sizeBytes":8,"deletable":true}}
        """
        let devices = #"{"devices":{"ios-26-4":[{"udid":"U","name":"iPhone","state":"Shutdown","dataPathSize":99999999}]}}"#
        let items = Simulators.parse(runtimes: Data(runtimes.utf8), devices: Data(devices.utf8))
        #expect(Set(items.map(\.action)) == [.simulatorRuntime("A"), .simulatorDevice("U")])
    }

    @Test func historyRoundTrips() throws {
        let box = try Sandbox()
        let store = Store(folder: URL(fileURLWithPath: box.home + "/store"))
        try store.save([snapshot(["/u": 5])], as: "h.json")
        #expect(store.load([Snapshot].self, from: "h.json")?.first?.folders == ["/u": 5])
    }
}
