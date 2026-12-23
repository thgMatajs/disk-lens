import Foundation

public struct Preflight: Identifiable, Sendable {
    public let item: CleanupItem
    /// Reason the item must stay; nil means it may be removed.
    public let blocker: String?
    public var id: String { item.id }
}

public struct CleanupOutcome: Identifiable, Codable, Sendable {
    public enum Status: String, Codable, Sendable { case removed, trashed, skipped, failed }
    public let path: String
    public let title: String
    public let size: Int64
    public let status: Status
    public let detail: String
    public var id: String { path }
}

/// The only type that removes anything. Every item is checked again immediately before its removal.
public struct Cleaner: Sendable {
    private let policy: SafetyPolicy
    private let repositories: [String]

    public init(policy: SafetyPolicy, repositories: [String]) {
        self.policy = policy
        self.repositories = repositories
    }

    /// The Trash goes first: emptied later, it would also erase what the same cleanup had just moved into it.
    public static func ordered(_ items: [CleanupItem]) -> [CleanupItem] {
        items.filter { $0.action == .emptyTrash } + items.filter { $0.action != .emptyTrash }
    }

    public func preflight(_ items: [CleanupItem], processes: ProcessSnapshot = .capture()) -> [Preflight] {
        items.parallelMap { Preflight(item: $0, blocker: blocker(for: $0, processes: processes)) }
    }

    func blocker(for item: CleanupItem, processes: ProcessSnapshot) -> String? {
        switch item.action {
        case .none:
            return "Este item é só para visualizar"
        case .emptyTrash:
            return item.path == policy.home + "/.Trash" ? nil : "Lixeira desconhecida"
        case .simulatorRuntime:
            return nil
        case let .simulatorDevice(udid):
            return Simulators.isBooted(udid) ? "O simulador está ligado ou não respondeu" : nil
        case let .worktree(gitDirectory):
            if case let .blocked(reason) = policy.verdict(for: item.path) { return reason }
            let current = GitInspector.inspect(Worktree(path: item.path, gitDirectory: gitDirectory, isMain: false), tree: nil)
            if current.status == .blocked || current.isMissing { return current.reason }
            return inUse(item.path, processes) ?? pendingWork(inside: item.path, except: item.path)
        case .remove:
            guard FileManager.default.fileExists(atPath: item.path) else { return "Não existe mais" }
            if case let .blocked(reason) = policy.verdict(for: item.path) { return reason }
            if let reason = inUse(item.path, processes) ?? pendingWork(inside: item.path) { return reason }
            return item.category == .builds ? trackedFiles(in: item) : nil
        }
    }

    private func inUse(_ path: String, _ processes: ProcessSnapshot) -> String? {
        guard processes.isReliable else { return "Não consegui conferir se está em uso" }
        let users = processes.users(of: path)
        return users.isEmpty ? nil : "Em uso por \(users.prefix(3).joined(separator: ", "))"
    }

    /// Looks at the disk instead of the last scan, which knows nothing about a repository created after it.
    private func pendingWork(inside path: String, except checked: String? = nil) -> String? {
        guard let inside = GitInspector.repositories(inside: path) else { return "Tem uma pasta que não consigo ler" }
        for repository in inside where repository != checked {
            if let reason = GitInspector.pendingWork(inRepository: repository, removing: path) {
                return "Repositório \((repository as NSString).lastPathComponent): \(reason)"
            }
        }
        return nil
    }

    private func trackedFiles(in item: CleanupItem) -> String? {
        let owner = repositories.filter { SafetyPolicy.isInside(item.path, $0) }.max { $0.count < $1.count }
        guard let owner, GitInspector.disposable([item.path], inRepository: owner).contains(item.path) else {
            return "Contém arquivos que o git acompanha"
        }
        return nil
    }

    public func clean(_ item: CleanupItem, permanently: Bool, processes: ProcessSnapshot) -> CleanupOutcome {
        if let blocker = blocker(for: item, processes: processes) { return outcome(item, .skipped, blocker) }
        do {
            switch item.action {
            case .none:
                return outcome(item, .skipped, "Só visualização")
            case .emptyTrash:
                for name in try FileManager.default.contentsOfDirectory(atPath: item.path) {
                    try FileManager.default.removeItem(atPath: item.path + "/" + name)
                }
                return outcome(item, .removed, "Lixeira esvaziada")
            case let .simulatorRuntime(identifier):
                return finish(item, Shell.run("/usr/bin/xcrun", ["simctl", "runtime", "delete", identifier], timeout: 300))
            case let .simulatorDevice(udid):
                return finish(item, Shell.run("/usr/bin/xcrun", ["simctl", "delete", udid], timeout: 300))
            case let .worktree(gitDirectory):
                let repository = (gitDirectory as NSString).deletingLastPathComponent
                return finish(item, GitInspector.git(repository, ["worktree", "remove", item.path], timeout: 300))
            case .remove:
                let url = URL(fileURLWithPath: item.path)
                if permanently { try FileManager.default.removeItem(at: url) } else { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
                guard !FileManager.default.fileExists(atPath: item.path) else { return outcome(item, .failed, "O item continua no lugar") }
                return outcome(item, permanently ? .removed : .trashed, permanently ? "Apagado" : "Na Lixeira")
            }
        } catch {
            return outcome(item, .failed, error.localizedDescription)
        }
    }

    private func finish(_ item: CleanupItem, _ result: ShellResult) -> CleanupOutcome {
        outcome(item, result.succeeded ? .removed : .failed, result.succeeded ? "Removido" : result.error)
    }

    private func outcome(_ item: CleanupItem, _ status: CleanupOutcome.Status, _ detail: String) -> CleanupOutcome {
        CleanupOutcome(path: item.path, title: item.title, size: item.size, status: status, detail: detail)
    }
}
