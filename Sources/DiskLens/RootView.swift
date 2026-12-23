import DiskLensCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            Sidebar()
            Rectangle().fill(palette.outline.opacity(0.5)).frame(width: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(edges: .top)
        .sheet(item: $model.review) { request in
            Themed { ReviewSheet(items: request.items) }.environment(model)
        }
        .alert("Algo não deu certo", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("Entendi") { model.problem = nil }
        } message: { Text(model.problem ?? "") }
    }

    @ViewBuilder private var content: some View {
        if model.screen == .settings {
            SettingsView()
        } else if model.screen == .history {
            HistoryView()
        } else if model.isScanning, model.result == nil {
            ScanningView()
        } else if model.result == nil {
            WelcomeView()
        } else {
            switch model.screen {
            case .explorer: ExplorerView()
            case .cleanup: CleanupView()
            case .worktrees: WorktreesView()
            case .files: LargeFilesView()
            default: OverviewView()
            }
        }
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.sm) {
                Image(systemName: "leaf.circle.fill").font(.system(size: 22)).foregroundStyle(palette.primary).accessibilityHidden(true)
                Text("Disk Lens").font(.section)
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.lg)

            ForEach(Screen.allCases) { screen in
                SidebarRow(screen: screen, isSelected: model.screen == screen) { model.screen = screen }
            }
            Spacer()
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("\(model.volume.free.bytes) livres").font(.bodyStrong)
                SizeBar(fraction: Double(model.volume.used) / Double(max(1, model.volume.total)))
                if let progress = model.progress {
                    Text("\(progress.files.formatted()) arquivos lidos").font(.caption).foregroundStyle(palette.inkMuted).monospacedDigit()
                    MeoButton(title: "Cancelar", variant: .outline) { model.cancelScan() }
                } else {
                    if let date = model.result?.date {
                        Text("Varrido \(date.relative)").font(.caption).foregroundStyle(palette.inkMuted)
                    }
                    MeoButton(title: "Varrer o disco", symbol: "arrow.clockwise", variant: .tonal) { Task { await model.scan() } }
                }
            }
            .padding(Spacing.md)
        }
        .padding(.horizontal, Spacing.md)
        .padding(.top, 44)
        .padding(.bottom, Spacing.md)
        .frame(width: 216)
        .background(palette.surfaceLow)
    }
}

private struct SidebarRow: View {
    @Environment(\.palette) private var palette
    @State private var isHovering = false
    let screen: Screen
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: screen.symbol).frame(width: 18).accessibilityHidden(true)
                Text(screen.rawValue).font(isSelected ? .bodyStrong : .bodyText)
                Spacer()
            }
            .foregroundStyle(isSelected ? palette.onPrimaryContainer : palette.ink)
            .padding(.horizontal, Spacing.md)
            .frame(height: 36)
            .background(isSelected ? palette.primaryContainer : isHovering ? palette.surfaceHigh : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: Spacing.xl) {
            Image(systemName: "leaf.circle.fill").font(.system(size: 56)).foregroundStyle(palette.primary).accessibilityHidden(true)
            Text("Veja para onde foi o seu disco").font(.pageTitle)
            Text("A varredura só lê. Nada é apagado sem você conferir a lista e confirmar.")
                .foregroundStyle(palette.inkMuted)
            if !model.hasFullDiskAccess { AccessCard().frame(maxWidth: 520) }
            MeoButton(title: model.hasFullDiskAccess ? "Varrer o disco" : "Varrer mesmo assim", symbol: "magnifyingglass",
                      variant: model.hasFullDiskAccess ? .primary : .outline) { Task { await model.scan() } }
        }
        .padding(Spacing.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AccessCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Badge(text: "Visão parcial", symbol: "eye.slash", tone: .warning)
                Text("Libere o Acesso Total ao Disco").font(.section)
                Text("Sem ele, o macOS esconde a Lixeira e dados de outros aplicativos, e pode pedir permissão pasta por pasta. Ligue o Disk Lens na lista e abra o aplicativo de novo.")
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                MeoButton(title: "Abrir Ajustes do Sistema", symbol: "lock.open") { NSWorkspace.shared.open(FullDiskAccess.settingsURL) }
            }
        }
    }
}

private struct ScanningView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        let progress = model.progress ?? ScanProgress()
        VStack(spacing: Spacing.lg) {
            Text(progress.bytes.bytes).font(.hero).monospacedDigit().contentTransition(.numericText())
            Text("\(progress.files.formatted()) arquivos lidos").foregroundStyle(palette.inkMuted).monospacedDigit()
            SizeBar(fraction: Double(progress.bytes) / Double(max(1, model.volume.dataUsed))).frame(width: 360)
            Text(progress.current.shortPath).font(.caption).foregroundStyle(palette.inkMuted).lineLimit(1).truncationMode(.middle).frame(width: 460)
            MeoButton(title: "Cancelar", variant: .outline) { model.cancelScan() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
