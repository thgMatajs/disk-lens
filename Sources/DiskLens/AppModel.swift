import DiskLensCore
import Observation
import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case overview = "Visão geral"
    case explorer = "Explorar"
    case cleanup = "Limpeza"
    case worktrees = "Worktrees"
    case files = "Arquivos grandes"
    case history = "Histórico"
    case settings = "Ajustes"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.50percent"
        case .explorer: "square.grid.2x2"
        case .cleanup: "sparkles"
        case .worktrees: "arrow.triangle.branch"
        case .files: "doc"
        case .history: "chart.line.uptrend.xyaxis"
        case .settings: "gearshape"
        }
    }
}

struct ReviewRequest: Identifiable {
    let id = UUID()
    let items: [CleanupItem]
}

@MainActor @Observable
final class AppModel {
    var screen: Screen = .overview
    var volume = VolumeInfo.current()
    var result: ScanResult?
    var progress: ScanProgress?
    /// True while suggestions and worktrees are still being worked out after the scan.
    var isAnalyzing = false
    var items: [CleanupItem] = []
    var worktrees: [Worktree] = []
    var isCheckingPullRequests = false
    var selection = Set<String>()
    var selectedWorktrees = Set<String>()
    var selectedFiles = Set<String>()
    var explorerPath = NSHomeDirectory()
    var review: ReviewRequest?
    var hasFullDiskAccess = FullDiskAccess.isGranted
    var problem: String?
    private(set) var snapshots: [Snapshot]
    private(set) var records: [CleanupRecord]
    private(set) var protected: [String]
    /// Bumped when the shared tree changes in place, so views that read it redraw.
    private(set) var treeVersion = 0

    private let store: Store
    private var scanner: DiskScanner?

    init(store: Store = Store()) {
        self.store = store
        snapshots = store.load([Snapshot].self, from: "snapshots.json") ?? []
        records = store.load([CleanupRecord].self, from: "cleanups.json") ?? []
        protected = store.load([String].self, from: "protected.json") ?? []
    }

    var policy: SafetyPolicy { SafetyPolicy(userProtected: protected) }
    var isScanning: Bool { progress != nil }
    var breakdown: UsageBreakdown? { result.map { UsageBreakdown(root: $0.root, volume: volume) } }

    var changes: [FolderChange] {
        guard snapshots.count > 1 else { return [] }
        return Growth.changes(from: snapshots[snapshots.count - 2], to: snapshots[snapshots.count - 1])
    }

    func refreshVolume() async {
        volume = await Task.detached { VolumeInfo.current() }.value
        hasFullDiskAccess = FullDiskAccess.isGranted
    }

    func scan() async {
        guard !isScanning else { return }
        let scanner = DiskScanner()
        self.scanner = scanner
        progress = ScanProgress()
        let ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                if self.isScanning { self.progress = scanner.progress }
            }
        }
        let finished = await Task.detached(priority: .userInitiated) { scanner.scan() }.value
        ticker.cancel()
        progress = nil
        self.scanner = nil
        guard !finished.wasCancelled else { return }
        await refreshVolume()
        result = finished
        clearSelections()
        record(Snapshot(result: finished, volume: volume))
        await analyze()
    }

    func cancelScan() { scanner?.cancel() }

    func analyze() async {
        guard let result else { return }
        isAnalyzing = true
        async let items = Task.detached { CleanupCatalog(result: result).items() }.value
        async let worktrees = Task.detached { GitInspector.worktrees(of: result.repositories, tree: result.root) }.value
        self.items = await items
        self.worktrees = await worktrees.sorted { $0.size > $1.size }
        isAnalyzing = false
    }

    func checkPullRequests() async {
        isCheckingPullRequests = true
        let current = worktrees
        worktrees = await Task.detached { GitInspector.withPullRequests(current) }.value
        isCheckingPullRequests = false
    }

    func protect(_ path: String) {
        guard !protected.contains(path) else { return }
        protected.append(path)
        persist(protected, "protected.json")
        clearSelections()
    }

    func unprotect(_ path: String) {
        protected.removeAll { $0 == path }
        persist(protected, "protected.json")
    }

    /// Why the app refuses to remove this path; nil when it can be sent to review.
    func refusal(for path: String) -> String? {
        if case let .blocked(reason) = policy.verdict(for: path) { reason } else { nil }
    }

    func ask(toRemove items: [CleanupItem]) {
        if !items.isEmpty { review = ReviewRequest(items: items) }
    }

    func item(for node: DirNode) -> CleanupItem {
        items.first { $0.path == node.path } ?? CleanupItem(path: node.path, title: node.name, size: node.total, category: .manual,
                                                            risk: .confirm, cost: "Escolhido por você; não sei se ele se regenera", modified: node.modified)
    }

    func item(for worktree: Worktree) -> CleanupItem {
        CleanupItem(path: worktree.path, title: worktree.name, size: worktree.size, category: .worktrees,
                    risk: worktree.status == .ready ? .regenerates : .confirm,
                    cost: "\(worktree.reason). A branch continua no repositório", action: .worktree(gitDirectory: worktree.gitDirectory))
    }

    func clean(_ items: [CleanupItem], permanently: Bool, progress: @escaping @MainActor (Int) -> Void) async -> CleanupRecord {
        let cleaner = Cleaner(policy: policy, repositories: result?.repositories ?? [])
        let before = VolumeInfo.freeBytes()
        let processes = await Task.detached { ProcessSnapshot.capture() }.value
        var outcomes: [CleanupOutcome] = []
        for (index, item) in Cleaner.ordered(items).enumerated() {
            outcomes.append(await Task.detached { cleaner.clean(item, permanently: permanently, processes: processes) }.value)
            progress(index + 1)
        }
        await refreshVolume()
        let record = CleanupRecord(date: .now, measuredGain: VolumeInfo.freeBytes() - before, outcomes: outcomes)
        records.append(record)
        persist(records, "cleanups.json")
        forget(outcomes.filter { $0.status == .removed || $0.status == .trashed }.map(\.path))
        return record
    }

    private func forget(_ paths: [String]) {
        let gone = Set(paths)
        paths.forEach { result?.root.forget($0) }
        items.removeAll { gone.contains($0.path) }
        worktrees.removeAll { gone.contains($0.path) }
        clearSelections()
        treeVersion += 1
    }

    private func clearSelections() {
        selection = []
        selectedWorktrees = []
        selectedFiles = []
    }

    private func record(_ snapshot: Snapshot) {
        snapshots = Array((snapshots + [snapshot]).suffix(120))
        persist(snapshots, "snapshots.json")
    }

    private func persist(_ value: some Encodable, _ name: String) {
        do { try store.save(value, as: name) } catch { problem = "Não consegui salvar \(name): \(error.localizedDescription)" }
    }
}
