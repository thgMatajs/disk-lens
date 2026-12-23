import Foundation

/// Decides which paths the app may remove, whatever the screen that asked for it.
public struct SafetyPolicy: Sendable {
    public enum Verdict: Equatable, Sendable {
        case allowed
        case blocked(String)
    }

    public let home: String
    public let userProtected: [String]

    private static let containers = [
        "Documents", "Desktop", "Downloads", "Library", "Applications", "Movies", "Music", "Pictures", "Public",
        ".Trash", ".config", ".local", ".local/share", ".local/bin", ".claude", ".codex", ".skynet",
        "Library/Application Support", "Library/Caches", "Library/Containers", "Library/Group Containers",
        "Library/Developer", "Library/Android", "Library/Android/sdk", "Library/Logs",
    ]
    private static let sealed = [
        ".ssh", ".gnupg", ".aws", ".kube", ".config/gh", ".config/gcloud", "Library/Keychains", "Library/Mail",
        "Library/Messages", "Library/Mobile Documents", "Library/CloudStorage", "Library/Preferences",
        "Library/Safari", "Library/Application Support/DiskLens", "Library/Application Support/AddressBook",
    ]

    /// Data owned by another program: removing it, or a file inside it, behind that program's back corrupts it.
    private static let managed = [
        (".colima", "Pertence ao Colima: limpe pelo Docker ou pelo Colima"),
        ("Library/Containers/com.docker.docker", "Pertence ao Docker: limpe por ele"),
        ("Library/Containers/com.utmapp.UTM", "Pertence ao UTM: remova a máquina por ele"),
        ("Library/Developer/CoreSimulator", "Pertence ao Xcode: use os simuladores na aba Limpeza"),
        (".claude/projects", "Histórico e memórias do Claude Code"),
        (".codex/sessions", "Histórico do Codex"),
    ]
    private static let bundles: Set = ["app", "avd", "utm", "photoslibrary", "git"]

    public init(home: String = NSHomeDirectory(), userProtected: [String] = []) {
        self.home = Self.canonical(home)
        self.userProtected = userProtected.map(Self.canonical)
    }

    /// Same location, one spelling: the Data volume mount point is dropped and /tmp becomes /private/tmp.
    public static func canonical(_ path: String) -> String {
        var value = path
        let mount = "/System/Volumes/Data/"
        if value.hasPrefix(mount) { value = "/" + value.dropFirst(mount.count) }
        for alias in ["/tmp", "/var"] where value == alias || value.hasPrefix(alias + "/") { value = "/private" + value }
        while value.count > 1, value.hasSuffix("/") { value.removeLast() }
        return value
    }

    public func verdict(for rawPath: String) -> Verdict {
        let path = Self.canonical(rawPath)
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard path.hasPrefix("/"), !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            return .blocked("Caminho inválido")
        }
        guard Self.isInside(path, home) || Self.isInside(path, "/private/tmp/claude-\(getuid())") else {
            return .blocked("Fora da sua pasta pessoal")
        }
        if parts.contains(where: { $0.lowercased() == ".git" }) { return .blocked("Dados internos do git") }
        if path.lowercased().contains(".photoslibrary") { return .blocked("Fototeca do Fotos") }
        if Self.containers.contains(where: { Self.same(path, home + "/" + $0) }) {
            return .blocked("Pasta estrutural: escolha itens dentro dela")
        }
        if let hit = Self.sealed.first(where: { overlaps(path, home + "/" + $0) }) {
            return .blocked("Protege dados sensíveis (\(hit))")
        }
        if let hit = Self.managed.first(where: { overlaps(path, home + "/" + $0.0) }) { return .blocked(hit.1) }
        if let bundle = parts.dropLast().first(where: { Self.bundles.contains((String($0) as NSString).pathExtension.lowercased()) }) {
            return .blocked("Faz parte de \(bundle): remova o conjunto inteiro")
        }
        if let hit = userProtected.first(where: { overlaps(path, $0) }) {
            return .blocked("Protegido por você: \((hit as NSString).lastPathComponent)")
        }
        let parent = (path as NSString).deletingLastPathComponent
        guard let resolved = realpath(parent, nil) else { return .blocked("A pasta não existe mais") }
        defer { free(resolved) }
        guard Self.same(Self.canonical(String(cString: resolved)), parent) else {
            return .blocked("O caminho passa por um link simbólico")
        }
        return .allowed
    }

    private func overlaps(_ path: String, _ other: String) -> Bool {
        Self.same(path, other) || Self.isInside(path, other) || Self.isInside(other, path)
    }

    private static func same(_ left: String, _ right: String) -> Bool { left.lowercased() == right.lowercased() }

    public static func isInside(_ path: String, _ folder: String) -> Bool {
        path.lowercased().hasPrefix(folder.lowercased() + "/")
    }
}
