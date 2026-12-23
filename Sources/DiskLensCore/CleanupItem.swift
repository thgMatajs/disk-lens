import Foundation

public enum Risk: String, Codable, Sendable, CaseIterable {
    case regenerates = "Regenera"
    case confirm = "Pede atenção"
    case keep = "Só visualizar"
}

public enum CleanupCategory: String, Codable, Sendable, CaseIterable {
    case builds = "Builds de projetos"
    case caches = "Caches de ferramentas"
    case appCaches = "Caches de aplicativos"
    case mobile = "Xcode e Android"
    case oldVersions = "Versões antigas"
    case logs = "Logs e temporários"
    case installers = "Instaladores baixados"
    case trash = "Lixeira"
    case machines = "Máquinas virtuais e contêineres"
    case histories = "Históricos de assistentes"
    case worktrees = "Worktrees"
    case manual = "Escolhidos por você"

    public var symbol: String {
        switch self {
        case .builds: "hammer"
        case .caches: "shippingbox"
        case .appCaches: "app.dashed"
        case .mobile: "iphone"
        case .oldVersions: "clock.arrow.circlepath"
        case .logs: "doc.text"
        case .installers: "arrow.down.circle"
        case .trash: "trash"
        case .machines: "server.rack"
        case .histories: "bubble.left.and.text.bubble.right"
        case .worktrees: "arrow.triangle.branch"
        case .manual: "hand.tap"
        }
    }
}

public enum CleanupAction: Sendable, Hashable {
    case remove
    case emptyTrash
    case simulatorRuntime(String)
    case simulatorDevice(String)
    case worktree(gitDirectory: String)
    case none
}

public struct CleanupItem: Identifiable, Sendable, Equatable {
    public let path: String
    public let title: String
    public let size: Int64
    public let category: CleanupCategory
    public let risk: Risk
    /// What the user pays for removing it.
    public let cost: String
    public let action: CleanupAction
    public let modified: Date?

    public var id: String { path }
    /// Commands and the Trash itself free space at once; ordinary files can go to the Trash first.
    public var supportsTrash: Bool { action == .remove }

    public init(path: String, title: String, size: Int64, category: CleanupCategory, risk: Risk, cost: String, action: CleanupAction = .remove, modified: Date? = nil) {
        self.path = path
        self.title = title
        self.size = size
        self.category = category
        self.risk = risk
        self.cost = cost
        self.action = action
        self.modified = modified
    }
}

public extension Array where Element == CleanupItem {
    var totalSize: Int64 { reduce(0) { $0 + $1.size } }
}
