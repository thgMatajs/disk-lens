import Foundation

/// One directory, or one large file, of a finished scan. Written only by the scanner; read-only afterwards.
public final class DirNode: Identifiable, @unchecked Sendable {
    public let name: String
    public private(set) weak var parent: DirNode?
    public let isFile: Bool
    public internal(set) var children: [DirNode] = []
    public internal(set) var total: Int64 = 0
    public internal(set) var fileCount = 0
    /// Bytes of files in this directory that are too small to have their own node.
    public internal(set) var looseBytes: Int64 = 0
    /// Bytes of subdirectories dropped from the tree for being tiny.
    public internal(set) var prunedBytes: Int64 = 0
    public internal(set) var newestChange: Int = 0
    public internal(set) var isDenied = false

    public var id: ObjectIdentifier { ObjectIdentifier(self) }

    public init(name: String, parent: DirNode?, isFile: Bool = false) {
        self.name = name
        self.parent = parent
        self.isFile = isFile
    }

    public var path: String {
        var parts: [String] = []
        var node: DirNode? = self
        while let current = node {
            parts.append(current.name)
            node = current.parent
        }
        let joined = parts.reversed().joined(separator: "/")
        return joined.isEmpty ? "/" : joined
    }

    public var ancestors: [DirNode] {
        var chain: [DirNode] = []
        var node: DirNode? = self
        while let current = node {
            chain.append(current)
            node = current.parent
        }
        return chain.reversed()
    }

    public var modified: Date? {
        newestChange > 0 ? Date(timeIntervalSince1970: TimeInterval(newestChange)) : nil
    }

    /// Looks a node up by absolute path; nil when it was not scanned or was too small to keep.
    public func node(at path: String) -> DirNode? {
        let base = name
        guard path == base || path.hasPrefix(base + "/") else { return nil }
        var current = self
        for part in path.dropFirst(base.count).split(separator: "/") {
            guard let next = current.children.first(where: { $0.name == part }) else { return nil }
            current = next
        }
        return current
    }

    /// Visits the tree top-down; returning false skips the node's children.
    public func walk(_ visit: (DirNode) -> Bool) {
        var stack = [self]
        while let node = stack.popLast() {
            if visit(node) { stack.append(contentsOf: node.children) }
        }
    }

    /// Drops a removed path from the tree and from every total above it, so screens stay right without a new scan.
    public func forget(_ path: String) {
        guard let gone = node(at: path), let owner = gone.parent else { return }
        owner.children.removeAll { $0 === gone }
        for ancestor in owner.ancestors {
            ancestor.total -= gone.total
            ancestor.fileCount -= gone.isFile ? 1 : gone.fileCount
        }
    }

    func aggregate(pruneBelow threshold: Int64) {
        var sum = looseBytes
        var count = fileCount
        var newest = newestChange
        var kept: [DirNode] = []
        kept.reserveCapacity(children.count)
        for child in children {
            if !child.isFile { child.aggregate(pruneBelow: threshold) }
            sum += child.total
            count += child.isFile ? 1 : child.fileCount
            newest = max(newest, child.newestChange)
            if child.total >= threshold || child.isDenied { kept.append(child) } else { prunedBytes += child.total }
        }
        kept.sort { $0.total > $1.total }
        children = kept
        total = sum
        fileCount = count
        newestChange = newest
    }
}
