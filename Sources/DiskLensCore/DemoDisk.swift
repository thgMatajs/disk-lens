#if DEBUG
import Foundation

/// An invented disk for screenshots: no name, path or size in it comes from a real machine.
public enum DemoDisk {
    public static let volume = VolumeInfo(total: 994 * gigabyte, free: 143 * gigabyte, dataUsed: 770 * gigabyte)
    private static let gigabyte: Int64 = 1_000_000_000

    private static let folders: [(String, Double)] = [
        ("~/Projetos/loja-web/node_modules", 2.4), ("~/Projetos/loja-web/dist", 0.6), ("~/Projetos/loja-web/src", 0.3),
        ("~/Projetos/app-receitas/build", 9.8), ("~/Projetos/app-receitas/.gradle", 1.9), ("~/Projetos/app-receitas/app", 0.7),
        ("~/Projetos/api-clima/target", 6.2), ("~/Projetos/api-clima/src", 0.2), ("~/Projetos/worktrees/receitas-login", 3.1),
        ("~/Projetos/worktrees/receitas-busca", 2.8), ("~/Projetos/worktrees/loja-pix", 1.7),
        ("~/Documents/Faculdade", 11), ("~/Documents/Contratos", 2.2), ("~/Movies/Viagens", 196), ("~/Movies/Aulas gravadas", 81),
        ("~/Pictures/Fotos exportadas", 128), ("~/Music/Ensaios", 17), ("~/Downloads/Instaladores", 14), ("~/Downloads/Artigos", 1.4),
        ("~/.gradle/caches", 21.5), ("~/.npm/_cacache", 5.7), ("~/.cache/uv", 4.3), ("~/.konan/dependencies", 3.9), ("~/.Trash/antigos", 6.4),
        ("~/Library/Developer/Xcode/DerivedData", 38.6), ("~/Library/Developer/Xcode/iOS DeviceSupport", 12.2),
        ("~/Library/Developer/CoreSimulator/Devices", 24), ("~/Library/Android/sdk", 27), ("~/Library/Caches/Homebrew", 3.4),
        ("~/Library/Caches/ms-playwright", 2.1), ("~/Library/Caches/Google", 1.8), ("~/Library/Application Support/Editor", 9),
        ("~/Library/Containers/com.docker.docker", 46), ("/Applications/Xcode.app", 17), ("/Applications/Android Studio.app", 4.2),
        ("/Applications/Editor de Vídeo.app", 6.1), ("/opt/homebrew", 13), ("/Library/Developer/Toolchains", 31), ("/private/var/db", 9),
    ]

    public static func scan(home: String) -> ScanResult {
        let root = DirNode(name: "", parent: nil)
        for (path, size) in folders {
            var node = root
            for part in expand(path, home).split(separator: "/").map(String.init) {
                if let known = node.children.first(where: { $0.name == part }) { node = known; continue }
                let child = DirNode(name: part, parent: node)
                node.children.append(child)
                node = child
            }
            node.looseBytes = Int64(size * Double(gigabyte))
            node.fileCount = Int(size * 1_800)
            node.newestChange = Int(Date.now.timeIntervalSince1970) - Int(size * 40_000)
        }
        root.aggregate(pruneBelow: 1)
        let repositories = ["loja-web", "app-receitas", "api-clima"].map { "\(home)/Projetos/\($0)" }
        return ScanResult(root: root, date: .now, duration: 21, repositories: repositories, denied: [], wasCancelled: false)
    }

    public static func items(in result: ScanResult, home: String) -> [CleanupItem] {
        let builds: [(String, Risk, String)] = [
            ("app-receitas/build", .regenerates, "O próximo build recompila"), ("api-clima/target", .regenerates, "O próximo build recompila"),
            ("loja-web/node_modules", .confirm, "Exige npm install"), ("app-receitas/.gradle", .regenerates, "O próximo build do projeto é mais lento"),
        ]
        let found = CleanupCatalog(result: result, home: home).items().filter { $0.path.hasPrefix(home) }
        return (found + builds.compactMap { path, risk, cost in
            result.root.node(at: "\(home)/Projetos/\(path)").map {
                CleanupItem(path: $0.path, title: path, size: $0.total, category: .builds, risk: risk, cost: cost, modified: $0.modified)
            }
        }).sorted { $0.size > $1.size }
    }

    public static func worktrees(in result: ScanResult, home: String) -> [Worktree] {
        func worktree(_ name: String, of repository: String, branch: String) -> Worktree {
            let path = "\(home)/Projetos/worktrees/\(name)"
            var worktree = Worktree(path: path, gitDirectory: "\(home)/Projetos/\(repository)/.git", isMain: false)
            worktree.branch = branch
            worktree.size = result.root.node(at: path)?.total ?? 0
            worktree.lastCommit = .now.addingTimeInterval(-Double(name.count) * 86_400)
            return worktree
        }
        var merged = worktree("receitas-login", of: "app-receitas", branch: "feat/login")
        merged.pullRequest = PullRequest(number: 128, state: "MERGED", url: "")
        var dirty = worktree("receitas-busca", of: "app-receitas", branch: "feat/busca")
        dirty.changes = [" M Busca.kt", "?? Filtro.kt"]
        var local = worktree("loja-pix", of: "loja-web", branch: "feat/pix")
        local.privateFiles = [".env"]
        return [merged, dirty, local]
    }

    /// Past scans of the same disk; the last one is the scan itself, and the one before it had less in a few folders.
    public static func snapshots(of result: ScanResult, home: String) -> [Snapshot] {
        let current = Snapshot(result: result, volume: volume)
        let growth: [(String, Int64)] = [("Library/Developer/Xcode/DerivedData", 14), ("Movies/Viagens", 9), (".gradle/caches", 6), ("Projetos/api-clima/target", 4)]
        var earlier = current.folders
        for (path, size) in growth {
            for folder in earlier.keys where folder == "\(home)/\(path)" || SafetyPolicy.isInside("\(home)/\(path)", folder) {
                earlier[folder]! -= size * gigabyte
            }
        }
        return zip([84, 66, 51, 37, 24, 11, 4], [598, 641, 627, 689, 672, 716, 737]).map { days, used in
            let past = VolumeInfo(total: volume.total, free: volume.total - Int64(used + 81) * gigabyte, dataUsed: Int64(used) * gigabyte)
            return Snapshot(date: .now.addingTimeInterval(-Double(days) * 86_400), volume: past, folders: earlier)
        } + [current]
    }

    private static func expand(_ path: String, _ home: String) -> String { path.hasPrefix("~") ? home + path.dropFirst() : path }
}
#endif
