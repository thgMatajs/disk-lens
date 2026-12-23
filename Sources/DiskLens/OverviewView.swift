import DiskLensCore
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            Page(title: "Visão geral", subtitle: "Onde o espaço está e o que dá para recuperar") {
                EmptyView()
            } content: {
                if let breakdown = model.breakdown { UsageCard(volume: model.volume, breakdown: breakdown) }
                if !model.hasFullDiskAccess { AccessCard() }
                HStack(alignment: .top, spacing: Spacing.lg) {
                    figure("Regenera sozinho", size(of: .regenerates), "Caches e builds que voltam no próximo uso", .cleanup)
                    figure("Pede atenção", size(of: .confirm), "Dá para apagar, mas tem um custo", .cleanup)
                    figure("Worktrees", model.worktrees.filter { !$0.isMain }.reduce(0) { $0 + $1.size }, worktreeNote, .worktrees)
                }
                HStack(alignment: .top, spacing: Spacing.lg) {
                    hotspots
                    changes
                }
            }
            .padding(.bottom, Spacing.xxxl)
        }
    }

    private var worktreeNote: String {
        let count = model.worktrees.filter { !$0.isMain && !$0.isMissing }.count
        return count == 1 ? "1 pasta de trabalho ligada a um clone" : "\(count) pastas de trabalho ligadas aos clones"
    }

    private func size(of risk: Risk) -> Int64 { model.items.filter { $0.risk == risk }.totalSize }

    private func figure(_ title: String, _ size: Int64, _ note: String, _ screen: Screen) -> some View {
        Button { model.screen = screen } label: {
            Card {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    HStack {
                        Text(title).font(.captionStrong).foregroundStyle(palette.inkMuted)
                        Spacer()
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(palette.inkMuted).accessibilityHidden(true)
                    }
                    if model.isAnalyzing { ProgressView().controlSize(.small).frame(height: 27) } else { Text(size.bytes).font(.figure) }
                    Text(note).font(.caption).foregroundStyle(palette.inkMuted).lineLimit(2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var hotspots: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("Maiores concentrações").font(.section)
                let nodes = model.result.map { Insights.hotspots(in: $0.root, limit: 10) } ?? []
                ForEach(nodes) { node in
                    Button { open(node) } label: {
                        VStack(spacing: Spacing.xs) {
                            HStack {
                                Text(node.path.shortPath).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: Spacing.md)
                                Text(node.total.bytes).font(.bodyStrong).monospacedDigit()
                            }
                            SizeBar(fraction: Double(node.total) / Double(max(1, nodes.first?.total ?? 1)))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pathMenu(node.path)
                }
            }
        }
    }

    private var changes: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text("Mudou desde a varredura anterior").font(.section)
                if model.changes.isEmpty {
                    Text(model.snapshots.count < 2 ? "A comparação aparece a partir da segunda varredura." : "Nenhuma pasta mudou mais de 100 MB.")
                        .foregroundStyle(palette.inkMuted)
                }
                ForEach(model.changes.prefix(10)) { ChangeRow(change: $0) }
            }
        }
    }

    private func open(_ node: DirNode) {
        model.explorerPath = node.isFile ? node.parent?.path ?? node.path : node.path
        model.screen = .explorer
    }
}

struct ChangeRow: View {
    @Environment(\.palette) private var palette
    let change: FolderChange

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: change.delta > 0 ? "arrow.up.right" : "arrow.down.right")
                .imageScale(.small)
                .foregroundStyle(palette.inkMuted)
                .accessibilityLabel(change.delta > 0 ? "Cresceu" : "Diminuiu")
            Text(change.path.shortPath).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: Spacing.md)
            Text((change.delta > 0 ? "+" : "−") + abs(change.delta).bytes).font(.bodyStrong).monospacedDigit()
        }
        .pathMenu(change.path)
    }
}

private struct UsageCard: View {
    private struct Part: Identifiable {
        let id: String
        let size: Int64
        let fill: AnyShapeStyle
        var isHatched = false
    }

    @Environment(\.palette) private var palette
    @State private var hovered: String?
    let volume: VolumeInfo
    let breakdown: UsageBreakdown

    private var parts: [Part] {
        [
            Part(id: "Desenvolvimento", size: breakdown.development, fill: AnyShapeStyle(palette.series[0])),
            Part(id: "Pastas pessoais e projetos", size: breakdown.personal, fill: AnyShapeStyle(palette.series[1])),
            Part(id: "Aplicativos e seus dados", size: breakdown.applications, fill: AnyShapeStyle(palette.series[2])),
            Part(id: "macOS", size: breakdown.system, fill: AnyShapeStyle(palette.inkMuted)),
            Part(id: "Não deu para ler", size: breakdown.unread, fill: AnyShapeStyle(.clear), isHatched: true),
            Part(id: "Livre", size: breakdown.free, fill: AnyShapeStyle(palette.surfaceHighest)),
        ]
    }

    var body: some View {
        Card(padding: Spacing.xxl) {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                    Text(volume.free.bytes).font(.hero)
                    Text("livres de \(volume.total.bytes)").font(.section).foregroundStyle(palette.inkMuted)
                }
                bar
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: Spacing.md) {
                    ForEach(parts) { legend($0) }
                }
                if breakdown.unread > 1 << 30 {
                    Text("\(breakdown.unread.bytes) estão em uso, mas nenhuma pasta que o aplicativo consegue ler explica esse espaço.")
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
            }
        }
    }

    private var bar: some View {
        GeometryReader { proxy in
            let visible = parts.filter { $0.size > 0 }
            let available = proxy.size.width - CGFloat(visible.count - 1) * 2
            HStack(spacing: 2) {
                ForEach(visible) { part in
                    Group {
                        if part.isHatched { Hatch() } else { Rectangle().fill(part.fill) }
                    }
                    .frame(width: max(2, available * CGFloat(part.size) / CGFloat(max(1, volume.total))))
                    .opacity(hovered == nil || hovered == part.id ? 1 : 0.35)
                    .onHover { hovered = $0 ? part.id : nil }
                    .help("\(part.id): \(part.size.bytes)")
                }
            }
        }
        .frame(height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }

    private func legend(_ part: Part) -> some View {
        HStack(spacing: Spacing.sm) {
            Group {
                if part.isHatched { Hatch() } else { Rectangle().fill(part.fill) }
            }
            .frame(width: 12, height: 12)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            VStack(alignment: .leading, spacing: 0) {
                Text(part.id).font(.caption).foregroundStyle(palette.inkMuted)
                Text(part.size.bytes).font(.bodyStrong)
            }
        }
        .onHover { hovered = $0 ? part.id : nil }
        .accessibilityElement(children: .combine)
    }
}
