import Foundation

/// How the whole disk is split for the overview. The parts add up to the disk's total size.
public struct UsageBreakdown: Sendable, Equatable {
    public let development: Int64
    public let personal: Int64
    public let applications: Int64
    public let system: Int64
    /// Used space the scan could not attribute to any readable folder.
    public let unread: Int64
    public let free: Int64

    private static let developmentFolders = [
        "Library/Developer", "Library/Android", "Library/Containers/com.utmapp.UTM", "Library/Containers/com.docker.docker",
    ]

    public init(root: DirNode, volume: VolumeInfo, home: String = NSHomeDirectory()) {
        func size(_ path: String) -> Int64 { root.node(at: path)?.total ?? 0 }
        let homeFolders = root.node(at: home)?.children ?? []
        let tools = Self.developmentFolders.reduce(0) { $0 + size(home + "/" + $1) }
        let hidden = homeFolders.filter { $0.name.hasPrefix(".") && $0.name != ".Trash" }.reduce(0) { $0 + $1.total }
        development = tools + hidden + size("/opt") + size("/Library/Developer") + size("/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime")
        applications = size("/Applications") + size(home + "/Applications") + size(home + "/Library") - tools
        personal = size(home) - hidden - size(home + "/Library") - size(home + "/Applications")
        unread = max(0, volume.dataUsed - root.total)
        free = volume.free
        system = max(0, volume.total - free - unread - development - applications - personal)
    }
}
