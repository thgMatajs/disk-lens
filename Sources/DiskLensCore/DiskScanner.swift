import Darwin
import Foundation

public struct ScanResult: Sendable {
    public let root: DirNode
    public let date: Date
    public let duration: TimeInterval
    public let repositories: [String]
    public let denied: [String]
    public let wasCancelled: Bool
}

public struct ScanProgress: Sendable {
    public var bytes: Int64 = 0
    public var files = 0
    public var current = ""

    public init() {}
}

/// Parallel, read-only walk of one volume. Sizes are allocated blocks, and a hard-linked file counts once.
public final class DiskScanner: @unchecked Sendable {
    public struct Options: Sendable {
        /// Prepended when opening a path, so the Data volume is read through its mount point and reported as "/Users/…".
        public var mountPrefix: String
        public var base: String
        public var largeFile: Int64 = 10 << 20
        public var pruneBelow: Int64 = 1 << 20
        public var workers = max(4, ProcessInfo.processInfo.activeProcessorCount)

        public init(mountPrefix: String, base: String) {
            self.mountPrefix = mountPrefix
            self.base = base
        }

        public static let dataVolume = Options(mountPrefix: "/System/Volumes/Data", base: "")
    }

    private struct Inode: Hashable {
        let device: dev_t
        let number: ino_t
    }

    private let options: Options
    private let condition = NSCondition()
    private var stack: [DirNode] = []
    private var active = 0
    private var cancelled = false
    private var state = ScanProgress()
    private var hardLinks = Set<Inode>()
    private var repositories: [String] = []
    private var denied: [String] = []

    public init(options: Options = .dataVolume) {
        self.options = options
    }

    public var progress: ScanProgress { condition.withLock { state } }

    public func cancel() {
        condition.withLock {
            cancelled = true
            condition.broadcast()
        }
    }

    public func scan() -> ScanResult {
        let started = Date()
        Self.keepCloudFilesOffline()
        let root = DirNode(name: options.base, parent: nil)
        var info = stat()
        guard lstat(options.mountPrefix + root.path, &info) == 0 else {
            root.isDenied = true
            return ScanResult(root: root, date: started, duration: 0, repositories: [], denied: [root.path], wasCancelled: false)
        }
        stack = [root]
        let device = info.st_dev
        DispatchQueue.concurrentPerform(iterations: options.workers) { _ in self.work(device: device) }
        root.aggregate(pruneBelow: options.pruneBelow)
        return ScanResult(
            root: root,
            date: started,
            duration: Date().timeIntervalSince(started),
            repositories: repositories.sorted(),
            denied: denied.sorted(),
            wasCancelled: cancelled
        )
    }

    /// Without this, listing an iCloud folder could download its contents.
    private static func keepCloudFilesOffline() {
        let materializeDataless: Int32 = 3
        let processScope: Int32 = 0
        let off: Int32 = 1
        _ = setiopolicy_np(materializeDataless, processScope, off)
    }

    private func work(device: dev_t) {
        while let node = next() {
            read(node, device: device)
            condition.withLock {
                active -= 1
                if active == 0, stack.isEmpty { condition.broadcast() }
            }
        }
    }

    private func next() -> DirNode? {
        condition.lock()
        defer { condition.unlock() }
        while true {
            if cancelled { return nil }
            if let node = stack.popLast() {
                active += 1
                return node
            }
            if active == 0 { return nil }
            condition.wait()
        }
    }

    private func read(_ node: DirNode, device: dev_t) {
        let path = node.path
        guard let directory = opendir(options.mountPrefix + path) else {
            if errno == EPERM || errno == EACCES {
                node.isDenied = true
                condition.withLock { denied.append(path) }
            }
            return
        }
        defer { closedir(directory) }

        let descriptor = dirfd(directory)
        let nameOffset = MemoryLayout<dirent>.offset(of: \.d_name)!
        var subdirectories: [DirNode] = []
        var bytes: Int64 = 0
        var files = 0
        var isRepository = false
        let now = Int(Date().timeIntervalSince1970)

        while let entry = readdir(directory) {
            let name = UnsafeRawPointer(entry).advanced(by: nameOffset).assumingMemoryBound(to: CChar.self)
            if strcmp(name, ".") == 0 || strcmp(name, "..") == 0 { continue }
            var info = stat()
            guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            if strcmp(name, ".git") == 0 { isRepository = true }

            if info.st_mode & S_IFMT == S_IFDIR {
                guard info.st_dev == device else { continue }
                subdirectories.append(DirNode(name: String(cString: name), parent: node))
                continue
            }
            if info.st_nlink > 1, !firstSighting(of: info) { continue }
            let size = Int64(info.st_blocks) * 512
            let changed = min(Int(info.st_mtimespec.tv_sec), now)
            bytes += size
            files += 1
            if size >= options.largeFile {
                let file = DirNode(name: String(cString: name), parent: node, isFile: true)
                file.total = size
                file.newestChange = changed
                node.children.append(file)
            } else {
                node.looseBytes += size
                node.fileCount += 1
                node.newestChange = max(node.newestChange, changed)
            }
        }
        node.children.append(contentsOf: subdirectories)

        condition.withLock {
            state.bytes += bytes
            state.files += files
            state.current = path
            if isRepository { repositories.append(path) }
            stack.append(contentsOf: subdirectories)
            if !subdirectories.isEmpty { condition.broadcast() }
        }
    }

    private func firstSighting(of info: stat) -> Bool {
        condition.withLock { hardLinks.insert(Inode(device: info.st_dev, number: info.st_ino)).inserted }
    }
}
