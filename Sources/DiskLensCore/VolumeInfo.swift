import Foundation

/// Space of the APFS container that holds the user's data.
public struct VolumeInfo: Codable, Sendable, Equatable {
    public var total: Int64
    public var free: Int64
    /// Blocks consumed by the Data volume alone, which is what a scan can be compared with.
    public var dataUsed: Int64
    public var used: Int64 { total - free }
    /// System, Preboot, Recovery and VM volumes sharing the container.
    public var systemVolumes: Int64 { max(0, used - dataUsed) }

    public init(total: Int64, free: Int64, dataUsed: Int64) {
        self.total = total
        self.free = free
        self.dataUsed = dataUsed
    }

    public static func freeBytes() -> Int64 {
        var info = statfs()
        guard statfs("/System/Volumes/Data", &info) == 0 else { return 0 }
        return Int64(info.f_bavail) * Int64(info.f_bsize)
    }

    public static func current() -> VolumeInfo {
        var info = statfs()
        guard statfs("/System/Volumes/Data", &info) == 0 else { return VolumeInfo(total: 0, free: 0, dataUsed: 0) }
        let block = Int64(info.f_bsize)
        let total = Int64(info.f_blocks) * block
        let free = Int64(info.f_bavail) * block
        return VolumeInfo(total: total, free: free, dataUsed: dataVolumeUsage() ?? total - free)
    }

    private static func dataVolumeUsage() -> Int64? {
        let result = Shell.run("/usr/sbin/diskutil", ["info", "-plist", "/System/Volumes/Data"], timeout: 15)
        guard let plist = try? PropertyListSerialization.propertyList(from: Data(result.output.utf8), format: nil),
              let info = plist as? [String: Any]
        else { return nil }
        return (info["CapacityInUse"] as? NSNumber)?.int64Value
    }
}

public enum FullDiskAccess {
    /// The TCC database is readable only by apps the user granted Full Disk Access to.
    public static var isGranted: Bool {
        let descriptor = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }

    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
}
