import Foundation

/// Turns a finished scan into concrete, explained cleanup suggestions. Reads only; removes nothing.
public struct CleanupCatalog {
    private struct Rule {
        let path: String
        let title: String
        let category: CleanupCategory
        let risk: Risk
        let cost: String
    }

    private static let rules: [Rule] = [
        Rule(path: ".gradle/caches", title: "Cache do Gradle", category: .caches, risk: .regenerates, cost: "O próximo build baixa e compila as dependências de novo"),
        Rule(path: ".gradle/wrapper/dists", title: "Distribuições do Gradle", category: .caches, risk: .regenerates, cost: "O wrapper baixa a versão usada de novo"),
        Rule(path: ".m2/repository", title: "Repositório local do Maven", category: .caches, risk: .confirm, cost: "Baixa de novo, menos os artefatos que você publicou só aqui"),
        Rule(path: ".npm/_cacache", title: "Cache do npm", category: .caches, risk: .regenerates, cost: "O próximo npm install baixa de novo"),
        Rule(path: ".npm/_npx", title: "Pacotes do npx", category: .caches, risk: .regenerates, cost: "O próximo npx baixa de novo"),
        Rule(path: ".cocoapods/repos", title: "Repositórios do CocoaPods", category: .caches, risk: .regenerates, cost: "O próximo pod install baixa de novo"),
        Rule(path: ".konan/dependencies", title: "Dependências do Kotlin/Native", category: .caches, risk: .regenerates, cost: "O próximo build iOS do Kotlin baixa de novo"),
        Rule(path: ".rembg", title: "Modelos do rembg", category: .caches, risk: .confirm, cost: "O modelo é baixado de novo no próximo uso"),
        Rule(path: "Library/Developer/Xcode/DerivedData", title: "DerivedData do Xcode", category: .mobile, risk: .regenerates, cost: "O próximo build do Xcode recompila tudo"),
        Rule(path: "Library/Developer/Xcode/iOS DeviceSupport", title: "Suporte a aparelhos iOS", category: .mobile, risk: .regenerates, cost: "O Xcode recria ao conectar o aparelho"),
        Rule(path: "Library/Developer/Xcode/Archives", title: "Archives do Xcode", category: .mobile, risk: .confirm, cost: "Perde os símbolos para ler falhas de versões já publicadas"),
        Rule(path: "Library/Application Support/Google/Chrome/OptGuideOnDeviceModel", title: "Modelo de IA local do Chrome", category: .appCaches, risk: .regenerates, cost: "O Chrome pode baixar de novo"),
        Rule(path: "Library/Application Support/Cursor/CachedData", title: "Código em cache do Cursor", category: .appCaches, risk: .regenerates, cost: "A próxima abertura do Cursor é mais lenta"),
        Rule(path: ".colima", title: "Máquina do Colima", category: .machines, risk: .keep, cost: "Guarda suas imagens, contêineres e volumes. Limpe pelo Docker"),
        Rule(path: "Library/Containers/com.docker.docker", title: "Docker Desktop", category: .machines, risk: .keep, cost: "Guarda suas imagens, contêineres e volumes. Limpe pelo Docker"),
        Rule(path: "Library/Containers/com.utmapp.UTM", title: "Máquinas do UTM", category: .machines, risk: .keep, cost: "Discos completos de máquinas virtuais. Remova pelo UTM"),
        Rule(path: ".claude/projects", title: "Conversas do Claude Code", category: .histories, risk: .keep, cost: "Histórico e memórias; não se regenera"),
        Rule(path: ".codex/sessions", title: "Conversas do Codex", category: .histories, risk: .keep, cost: "Histórico; não se regenera"),
    ]

    private static let buildFolders: [String: (Risk, String)] = [
        "build": (.regenerates, "O próximo build recompila"),
        ".gradle": (.regenerates, "O próximo build do projeto é mais lento"),
        ".kotlin": (.regenerates, "O próximo build do projeto é mais lento"),
        ".angular": (.regenerates, "O próximo ng serve ou build é mais lento"),
        ".jest-cache": (.regenerates, "A próxima execução dos testes é mais lenta"),
        ".next": (.regenerates, "O próximo build recompila"),
        ".build": (.regenerates, "O próximo build do Swift recompila"),
        ".dart_tool": (.regenerates, "O próximo build do Flutter recria"),
        "DerivedData": (.regenerates, "O próximo build do Xcode recompila"),
        ".xcode-derived": (.regenerates, "O próximo build do Xcode recompila"),
        "target": (.regenerates, "O próximo build recompila"),
        "dist": (.confirm, "Recriado pelo build, se o comando ainda funcionar"),
        "Pods": (.confirm, "Exige pod install"),
        "node_modules": (.confirm, "Exige npm install"),
        ".venv": (.confirm, "Exige recriar o ambiente Python"),
        "venv": (.confirm, "Exige recriar o ambiente Python"),
    ]

    private let result: ScanResult
    private let home: String
    private let now: Date
    private static let relevant: Int64 = 50 << 20

    public init(result: ScanResult, home: String = NSHomeDirectory(), now: Date = Date()) {
        self.result = result
        self.home = home
        self.now = now
    }

    public func items() -> [CleanupItem] {
        var found = ruleItems() + projectBuilds() + toolCaches() + appCaches() + oldVersions()
        found += androidImages() + strayDerivedData() + logs() + sessionTemporaries() + installers() + trash()
        found += Simulators.items()
        var seen = Set<String>()
        return found.filter { seen.insert($0.path).inserted }.sorted { $0.size > $1.size }
    }

    private func node(_ relative: String) -> DirNode? { result.root.node(at: home + "/" + relative) }

    private func item(_ node: DirNode, _ title: String? = nil, _ category: CleanupCategory, _ risk: Risk, _ cost: String) -> CleanupItem {
        CleanupItem(path: node.path, title: title ?? node.name, size: node.total, category: category, risk: risk, cost: cost,
                    action: risk == .keep ? .none : .remove, modified: node.modified)
    }

    private func ruleItems() -> [CleanupItem] {
        Self.rules.compactMap { rule in
            guard let node = node(rule.path), node.total >= Self.relevant else { return nil }
            return item(node, rule.title, rule.category, rule.risk, rule.cost)
        }
    }

    func projectBuilds() -> [CleanupItem] {
        guard let homeNode = result.root.node(at: home) else { return [] }
        let repositories = Set(result.repositories)
        var candidates: [String: [DirNode]] = [:]
        for folder in homeNode.children where !folder.name.hasPrefix(".") && folder.name != "Library" {
            folder.walk { node in
                if node.isFile || node.name == ".git" { return false }
                guard Self.buildFolders[node.name] != nil else { return true }
                if node.total >= Self.relevant,
                   let owner = node.ancestors.dropLast().last(where: { repositories.contains($0.path) }) {
                    candidates[owner.path, default: []].append(node)
                }
                return false
            }
        }
        return candidates.map { ($0.key, $0.value) }.parallelMap { repository, nodes -> [CleanupItem] in
            let disposable = GitInspector.disposable(nodes.map(\.path), inRepository: repository)
            return nodes.filter { disposable.contains($0.path) }.map { node in
                let (risk, cost) = Self.buildFolders[node.name]!
                let relative = node.path.dropFirst((repository as NSString).deletingLastPathComponent.count + 1)
                return item(node, String(relative), .builds, risk, cost)
            }
        }.flatMap { $0 }
    }

    private func toolCaches() -> [CleanupItem] {
        (node(".cache")?.children ?? []).filter { $0.total >= Self.relevant }.map {
            item($0, "Cache de \($0.name)", .caches, .regenerates, "A ferramenta recria no próximo uso")
        }
    }

    private func appCaches() -> [CleanupItem] {
        let known = ["Homebrew", "pip", "Yarn", "CocoaPods", "node-gyp", "Google", "JetBrains", "org.swift.swiftpm", "ms-playwright", "typescript"]
        return (node("Library/Caches")?.children ?? []).filter { $0.total >= Self.relevant }.map { cache in
            let isKnown = known.contains(cache.name) || cache.name.hasSuffix(".ShipIt")
            let cost = switch cache.name {
            case "Homebrew": "Só os downloads. As versões instaladas não são tocadas"
            case "ms-playwright": "Exige playwright install para voltar a testar no navegador"
            default: isKnown ? "Baixado de novo quando for preciso" : "Cache do aplicativo; feche-o antes"
            }
            return item(cache, cache.name, .appCaches, isKnown && cache.name != "ms-playwright" ? .regenerates : .confirm, cost)
        }
    }

    private func oldVersions() -> [CleanupItem] {
        var items: [CleanupItem] = []
        for vendor in ["Google", "JetBrains"] {
            for place in ["Application Support", "Caches", "Logs"] {
                let folders = (node("Library/\(place)/\(vendor)")?.children ?? []).filter { $0.name.contains(#/\d{4}\.\d/#) }
                for old in Self.allButNewest(folders) where old.total >= 10 << 20 {
                    let cost = place == "Application Support" ? "Configurações e plugins de uma versão anterior" : "Sobra de uma versão anterior"
                    items.append(item(old, "\(old.name) (\(place))", .oldVersions, .confirm, cost))
                }
            }
        }
        let prebuilt = (node(".konan")?.children ?? []).filter { $0.name.hasPrefix("kotlin-native-prebuilt") }
        items += Self.allButNewest(prebuilt).map { item($0, nil, .oldVersions, .confirm, "Projetos nessa versão do Kotlin baixam de novo") }
        let claude = home + "/.local/bin/claude"
        if let current = try? FileManager.default.destinationOfSymbolicLink(atPath: claude) {
            let versions = node(".local/share/claude/versions")?.children ?? []
            items += versions.filter { $0.name != (current as NSString).lastPathComponent }.map {
                item($0, "Claude Code \($0.name)", .oldVersions, .regenerates, "Versão que o comando claude não usa mais")
            }
        }
        return items
    }

    /// Groups "AndroidStudio2026.1.2" and "AndroidStudio2026.2.2" by product and returns every version but the latest.
    static func allButNewest(_ nodes: [DirNode]) -> [DirNode] {
        Dictionary(grouping: nodes) { String($0.name.prefix { !$0.isNumber }) }.values.flatMap { group in
            group.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.dropLast()
        }
    }

    private func androidImages() -> [CleanupItem] {
        guard let images = node("Library/Android/sdk/system-images") else { return [] }
        let devices = (try? FileManager.default.contentsOfDirectory(atPath: home + "/.android/avd")) ?? []
        let used = devices.compactMap { try? String(contentsOfFile: "\(home)/.android/avd/\($0)/config.ini", encoding: .utf8) }.joined()
        return images.children.flatMap(\.children).flatMap(\.children).filter { $0.total >= Self.relevant }.compactMap { image in
            let relative = image.path.dropFirst(images.path.count + 1)
            guard !used.contains(relative) else { return nil }
            return item(image, "Android \(relative)", .mobile, .confirm, "Nenhum emulador usa. Volta pelo SDK Manager")
        }
    }

    private func strayDerivedData() -> [CleanupItem] {
        guard let logs = node("Library/Logs") else { return [] }
        var items: [CleanupItem] = []
        logs.walk { node in
            guard node.name == "DerivedData" else { return !node.isFile }
            if node.total >= Self.relevant {
                items.append(item(node, "DerivedData em \(node.path.dropFirst(logs.path.count + 1))", .mobile, .regenerates, "O próximo build recompila e baixa os pacotes"))
            }
            return false
        }
        return items
    }

    private func logs() -> [CleanupItem] {
        guard let homeNode = result.root.node(at: home) else { return [] }
        let extensions: Set = ["log", "out", "hprof", "ips", "trace"]
        var items: [CleanupItem] = []
        homeNode.walk { node in
            if node.isFile, node.total >= 2 * Self.relevant, extensions.contains((node.name as NSString).pathExtension.lowercased()) {
                items.append(item(node, nil, .logs, .confirm, "Perde o conteúdo deste registro"))
            }
            return node.name != ".git"
        }
        return items
    }

    private func sessionTemporaries() -> [CleanupItem] {
        let sessions = result.root.node(at: "/private/tmp/claude-\(getuid())/s")?.children ?? []
        return sessions.filter { $0.total >= Self.relevant }.map { session in
            let days = session.modified.map { Int(now.timeIntervalSince($0) / 86_400) } ?? 0
            return item(session, "Sessão \(session.name) do Claude", .logs, .confirm, days < 3 ? "Usada há menos de 3 dias; uma sessão retomada pode precisar" : "Parada há \(days) dias")
        }
    }

    private func installers() -> [CleanupItem] {
        let extensions: Set = ["dmg", "pkg", "xip", "iso", "ipsw"]
        return (node("Downloads")?.children ?? [])
            .filter { $0.isFile && $0.total >= Self.relevant && extensions.contains(($0.name as NSString).pathExtension.lowercased()) }
            .map { item($0, nil, .installers, .confirm, "Baixe de novo se precisar reinstalar") }
    }

    private func trash() -> [CleanupItem] {
        guard let trash = node(".Trash"), trash.total > 0 else { return [] }
        return [CleanupItem(path: trash.path, title: "Esvaziar a Lixeira", size: trash.total, category: .trash, risk: .confirm,
                            cost: "Apaga de vez tudo o que está nela", action: .emptyTrash, modified: trash.modified)]
    }
}

/// Simulator data is owned by CoreSimulator, so it is listed and removed through `simctl` only.
enum Simulators {
    private struct Runtime: Decodable {
        let identifier: String
        let runtimeIdentifier: String?
        let version: String?
        let platformIdentifier: String?
        let sizeBytes: Int64?
        let deletable: Bool?
    }

    private struct Device: Decodable {
        let udid: String
        let name: String
        let state: String
        let isAvailable: Bool?
        let dataPathSize: Int64?
        let lastBootedAt: String?
    }

    private struct DeviceList: Decodable { let devices: [String: [Device]] }

    static func items() -> [CleanupItem] {
        let runtimes = simctl(["runtime", "list", "-j"])
        let devices = simctl(["list", "devices", "-j"])
        return parse(runtimes: Data(runtimes.utf8), devices: Data(devices.utf8))
    }

    static func parse(runtimes: Data, devices: Data) -> [CleanupItem] {
        guard let list = try? JSONDecoder().decode(DeviceList.self, from: devices).devices else { return [] }
        let installed = (try? JSONDecoder().decode([String: Runtime].self, from: runtimes)) ?? [:]
        let unusedRuntimes = installed.values.filter { runtime in
            runtime.deletable == true && (list[runtime.runtimeIdentifier ?? ""] ?? []).isEmpty
        }
        let unused: [CleanupItem] = unusedRuntimes.map { runtime in
            CleanupItem(path: "simctl://runtime/\(runtime.identifier)", title: "Runtime de simulador \(runtime.version ?? "")", size: runtime.sizeBytes ?? 0,
                        category: .mobile, risk: .confirm, cost: "Nenhum simulador usa. Volta pelo Xcode", action: .simulatorRuntime(runtime.identifier))
        }
        let occupied: [Device] = list.values.flatMap { $0 }.filter { ($0.dataPathSize ?? 0) >= 52_428_800 }
        let simulators: [CleanupItem] = occupied.map { device in
            let booted = device.lastBootedAt.flatMap { try? Date($0, strategy: .iso8601) }
            return CleanupItem(path: "simctl://device/\(device.udid)", title: "Simulador \(device.name)", size: device.dataPathSize ?? 0, category: .mobile,
                        risk: device.isAvailable == false ? .regenerates : .confirm,
                        cost: "Perde os aplicativos e dados instalados nele", action: .simulatorDevice(device.udid),
                        modified: booted)
        }
        return unused + simulators
    }

    static func simctl(_ arguments: [String]) -> String {
        guard FileManager.default.fileExists(atPath: "/Applications/Xcode.app") else { return "" }
        return Shell.run("/usr/bin/xcrun", ["simctl"] + arguments, timeout: 30).output
    }

    static func isBooted(_ udid: String) -> Bool {
        let list = try? JSONDecoder().decode(DeviceList.self, from: Data(simctl(["list", "devices", "-j"]).utf8)).devices
        return list?.values.flatMap { $0 }.first { $0.udid == udid }?.state != "Shutdown"
    }
}
