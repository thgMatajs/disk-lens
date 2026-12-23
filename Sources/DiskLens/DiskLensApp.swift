import DiskLensCore
import SwiftUI

@main
enum Launcher {
    static func main() {
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > index + 1 {
            return Preview.render(into: CommandLine.arguments[index + 1])
        }
        #endif
        DiskLensApp.main()
    }
}

struct DiskLensApp: App {
    @State private var model = AppModel()
    @AppStorage("appearance") private var appearance = Appearance.system

    init() { Font.registerBundled() }

    var body: some Scene {
        Window("Disk Lens", id: "main") {
            Themed { RootView() }
                .environment(model)
                .preferredColorScheme(appearance.scheme)
                .frame(minWidth: 1000, minHeight: 660)
                .task {
                    if model.hasFullDiskAccess, !model.snapshots.isEmpty { await model.scan() }
                }
                .task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(60))
                        await model.refreshVolume()
                    }
                }
        }
        .defaultSize(width: 1220, height: 800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Varrer o disco") { Task { await model.scan() } }.keyboardShortcut("r").disabled(model.isScanning)
            }
        }

        MenuBarExtra {
            MenuBarContent().environment(model)
        } label: {
            let isLow = model.volume.free < model.volume.total / 10
            Label(model.volume.free.bytes, systemImage: isLow ? "externaldrive.badge.exclamationmark" : "internaldrive")
                .labelStyle(.titleAndIcon)
        }
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system = "Sistema"
    case light = "Claro"
    case dark = "Escuro"

    var id: String { rawValue }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

private struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("\(model.volume.free.bytes) livres de \(model.volume.total.bytes)")
        Divider()
        Button("Abrir o Disk Lens") { show(model.screen) }
        Button("Ver sugestões de limpeza") { show(.cleanup) }
        Button(model.isScanning ? "Varrendo…" : "Varrer agora") { Task { await model.scan() } }.disabled(model.isScanning)
        Divider()
        Button("Encerrar") { NSApp.terminate(nil) }
    }

    private func show(_ screen: Screen) {
        model.screen = screen
        openWindow(id: "main")
        NSApp.activate()
    }
}
