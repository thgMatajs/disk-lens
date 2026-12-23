import Foundation

public struct Snapshot: Codable, Identifiable, Sendable {
    public let date: Date
    public let volume: VolumeInfo
    /// Size of every folder above the recording threshold, by path.
    public let folders: [String: Int64]
    public var id: Date { date }

    public init(date: Date, volume: VolumeInfo, folders: [String: Int64]) {
        self.date = date
        self.volume = volume
        self.folders = folders
    }

    public init(result: ScanResult, volume: VolumeInfo) {
        var folders: [String: Int64] = [:]
        result.root.walk { node in
            guard !node.isFile, node.total >= 100 << 20 else { return false }
            folders[node.path] = node.total
            return true
        }
        self.init(date: result.date, volume: volume, folders: folders)
    }
}

public struct FolderChange: Identifiable, Sendable, Equatable {
    public let path: String
    public let delta: Int64
    public var id: String { path }
}

public struct CleanupRecord: Codable, Identifiable, Sendable {
    public let date: Date
    public let measuredGain: Int64
    public let outcomes: [CleanupOutcome]
    public var id: Date { date }

    public init(date: Date, measuredGain: Int64, outcomes: [CleanupOutcome]) {
        self.date = date
        self.measuredGain = measuredGain
        self.outcomes = outcomes
    }
}

public enum Growth {
    /// The deepest folders that explain what changed, so a grown child is not repeated through all its parents.
    public static func changes(from old: Snapshot, to new: Snapshot, minimum: Int64 = 100 << 20) -> [FolderChange] {
        var deltas: [String: Int64] = [:]
        for path in Set(old.folders.keys).union(new.folders.keys) {
            let delta = (new.folders[path] ?? 0) - (old.folders[path] ?? 0)
            if abs(delta) >= minimum { deltas[path] = delta }
        }
        var explained: [String: Int64] = [:]
        for (path, delta) in deltas {
            let parent = (path as NSString).deletingLastPathComponent
            if parent != path { explained[parent, default: 0] += delta }
        }
        return deltas.compactMap { path, delta in
            let own = delta - (explained[path] ?? 0)
            return abs(own) >= minimum ? FolderChange(path: path, delta: own) : nil
        }.sorted { abs($0.delta) > abs($1.delta) }
    }
}

public enum Insights {
    /// Largest non-overlapping folders worth opening: descends while a single child explains most of its parent.
    public static func hotspots(in root: DirNode, minimum: Int64 = 1 << 30, limit: Int = 12) -> [DirNode] {
        var found: [DirNode] = []
        var stack = [root]
        while let node = stack.popLast() {
            let large = node.children.filter { $0.total >= minimum }
            let isScattered = large.isEmpty || large.reduce(0) { $0 + $1.total } < node.total / 2
            if isScattered || isBundle(node) { found.append(node) } else { stack.append(contentsOf: large) }
        }
        return Array(found.sorted { $0.total > $1.total }.prefix(limit))
    }

    static func isBundle(_ node: DirNode) -> Bool {
        ["app", "utm", "photoslibrary", "avd"].contains((node.name as NSString).pathExtension)
    }

    public static func largeFiles(in root: DirNode, minimum: Int64 = 100 << 20) -> [DirNode] {
        var files: [DirNode] = []
        root.walk { node in
            if node.isFile, node.total >= minimum { files.append(node) }
            return node.total >= minimum
        }
        return files.sorted { $0.total > $1.total }
    }
}

/// Small JSON documents under Application Support. Nothing leaves the machine.
public struct Store: Sendable {
    private let folder: URL

    public init(folder: URL = URL.applicationSupportDirectory.appending(path: "DiskLens")) {
        self.folder = folder
    }

    public func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: folder.appending(path: name))).flatMap { try? decoder.decode(type, from: $0) }
    }

    public func save(_ value: some Encodable, as name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: folder.appending(path: name), options: .atomic)
    }
}

public extension Int64 {
    /// Decimal units, matching Finder and System Settings.
    var bytes: String { formatted(.byteCount(style: .file).locale(Locale(identifier: "pt_BR"))) }
}
