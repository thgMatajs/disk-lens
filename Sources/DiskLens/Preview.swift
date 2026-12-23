#if DEBUG
import DiskLensCore
import SwiftUI

/// Development aid: `DiskLens --render <folder>` scans, then writes every screen as PNG in both appearances.
/// With `--demo` it shows an invented disk instead, which is how the README pictures are made. Release builds leave all of it out.
@MainActor
enum Preview {
    static func render(into folder: String) {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Font.registerBundled()
        Task {
            let store = FileManager.default.temporaryDirectory.appending(path: "disklens-preview-\(UUID().uuidString)")
            let isDemo = CommandLine.arguments.contains("--demo")
            let demo = isDemo ? DemoDisk.scan(home: NSHomeDirectory()) : nil
            try? Store(folder: store).save(demo.map { DemoDisk.snapshots(of: $0, home: NSHomeDirectory()) } ?? samples(), as: "snapshots.json")
            let model = AppModel(store: Store(folder: store))
            if let demo {
                show(demo, in: model)
            } else {
                await model.scan()
                summarize(model)
            }
            let overviewHeight: CGFloat = isDemo ? 900 : 1420
            for screen in Screen.allCases {
                model.screen = screen
                for scheme in [ColorScheme.light, .dark] {
                    await save(Themed { RootView() }.environment(model), scheme, CGSize(width: 1220, height: screen == .overview ? overviewHeight : 800), "\(folder)/\(screen)-\(scheme).png")
                }
            }
            if !isDemo {
                let sample = Array(model.items.prefix(9))
                await save(Themed { ReviewSheet(items: sample) }.environment(model), .light, CGSize(width: 640, height: 560), "\(folder)/review-light.png", wait: 9)
            }
            try? FileManager.default.removeItem(at: store)
            exit(0)
        }
        NSApplication.shared.run()
    }

    private static func show(_ result: ScanResult, in model: AppModel) {
        let home = NSHomeDirectory()
        model.volume = DemoDisk.volume
        model.hasFullDiskAccess = true
        model.result = result
        model.items = DemoDisk.items(in: result, home: home)
        model.worktrees = DemoDisk.worktrees(in: result, home: home)
        model.selection = Set(model.items.filter { $0.risk == .regenerates }.map(\.id))
    }

    /// Invented past scans, so the history chart can be checked; never written to the real store.
    private static func samples() -> [Snapshot] {
        let volume = VolumeInfo.current()
        return [90, 62, 55, 31, 12, 3].enumerated().map { index, days in
            let used = volume.used - Int64((index * 37) % 90) * 1_000_000_000
            return Snapshot(date: .now.addingTimeInterval(-Double(days) * 86_400),
                            volume: VolumeInfo(total: volume.total, free: volume.total - used, dataUsed: used), folders: [:])
        }
    }

    private static func summarize(_ model: AppModel) {
        guard let result = model.result else { return }
        print("scan \(Int(result.duration))s, \(result.root.fileCount) files, \(result.root.total.bytes), denied \(result.denied.count), repositories \(result.repositories.count)")
        print("volume", model.volume, "breakdown", model.breakdown as Any)
        for item in model.items { print("ITEM", item.size.bytes, item.category.rawValue, "|", item.risk.rawValue, "|", item.title, "|", item.path) }
        for status in Worktree.Status.allCases { print("WT", status.rawValue, model.worktrees.filter { $0.status == status }.count) }
    }

    private static func save(_ view: some View, _ scheme: ColorScheme, _ size: CGSize, _ path: String, wait: Double = 1.2) async {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme).frame(width: size.width, height: size.height))
        window.contentView = host
        window.orderBack(nil)
        try? await Task.sleep(for: .seconds(wait))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        window.close()
    }
}
#endif
