import DiskLensCore
import SwiftUI

/// The single door to any removal: check, show, confirm, run, report.
struct ReviewSheet: View {
    private enum Step {
        case checking
        case ready([Preflight])
        case cleaning(done: Int, total: Int)
        case finished(CleanupRecord)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.checking
    @State private var isPermanent = false
    let items: [CleanupItem]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            switch step {
            case .checking:
                EmptyState(symbol: "magnifyingglass", title: "Conferindo \(items.count == 1 ? "1 item" : "\(items.count) itens")", message: "Procurando arquivos abertos, trabalho não salvo no git e pastas protegidas.")
            case let .ready(checks):
                ready(checks)
            case let .cleaning(done, total):
                Spacer()
                Text("Limpando \(done) de \(total)").font(.pageTitle).monospacedDigit()
                SizeBar(fraction: Double(done) / Double(max(1, total)))
                Spacer()
            case let .finished(record):
                finished(record)
            }
        }
        .padding(Spacing.xxl)
        .frame(width: 640, height: 560)
        .interactiveDismissDisabled(isBusy)
        .task { await check() }
    }

    private var isBusy: Bool { if case .cleaning = step { true } else { false } }

    private func check() async {
        let cleaner = Cleaner(policy: model.policy, repositories: model.result?.repositories ?? [])
        let items = items
        step = .ready(await Task.detached { cleaner.preflight(items) }.value)
    }

    @ViewBuilder private func ready(_ checks: [Preflight]) -> some View {
        let allowed = checks.filter { $0.blocker == nil }.map(\.item)
        let blocked = checks.filter { $0.blocker != nil }
        let hasTrashable = allowed.contains(where: \.supportsTrash)
        let hasDirect = allowed.contains { !$0.supportsTrash }
        Text(allowed.isEmpty ? "Nada pode ser limpo agora" : "Limpar \(allowed.totalSize.bytes)?").font(.pageTitle)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(allowed) { row($0.title, $0.path, $0.cost, $0.size, "checkmark.circle") }
                if !blocked.isEmpty {
                    Text("Vão ficar onde estão").font(.section).padding(.top, Spacing.lg)
                    ForEach(blocked) { row($0.item.title, $0.item.path, $0.blocker ?? "", $0.item.size, "hand.raised") }
                }
            }
        }
        if hasTrashable {
            Toggle(isOn: $isPermanent) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Apagar de vez").font(.bodyStrong)
                    Text(isPermanent ? "Libera o espaço agora e não tem volta" : "Vai para a Lixeira: dá para desfazer, e o espaço só volta ao esvaziá-la")
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
        }
        if hasDirect {
            Label("Worktrees, simuladores e a própria Lixeira são apagados de vez, sem passar pela Lixeira.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(palette.inkMuted)
        }
        HStack {
            Spacer()
            MeoButton(title: "Cancelar", variant: .outline) { dismiss() }.keyboardShortcut(.cancelAction)
            if !allowed.isEmpty {
                let isFinal = isPermanent || hasDirect
                MeoButton(title: !isFinal ? "Mover para a Lixeira" : isPermanent || !hasTrashable ? "Apagar de vez" : "Limpar tudo", symbol: "trash", variant: isFinal ? .danger : .primary) {
                    Task { await run(allowed) }
                }
            }
        }
    }

    private func run(_ allowed: [CleanupItem]) async {
        step = .cleaning(done: 0, total: allowed.count)
        let record = await model.clean(allowed, permanently: isPermanent) { step = .cleaning(done: $0, total: allowed.count) }
        step = .finished(record)
    }

    @ViewBuilder private func finished(_ record: CleanupRecord) -> some View {
        let left = record.outcomes.filter { $0.status == .skipped || $0.status == .failed }
        let trashed = record.outcomes.filter { $0.status == .trashed }
        Text(record.measuredGain > 0 ? "\(record.measuredGain.bytes) liberados" : "Limpeza concluída").font(.pageTitle)
        Text("Medido no disco antes e depois; outros programas também gravam nesse meio-tempo.").font(.caption).foregroundStyle(palette.inkMuted)
        if !trashed.isEmpty {
            Text("\(trashed.reduce(0) { $0 + $1.size }.bytes) estão na Lixeira. O espaço volta quando você a esvaziar.")
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(left + record.outcomes.filter { $0.status == .removed || $0.status == .trashed }) { outcome in
                    let isDone = outcome.status == .removed || outcome.status == .trashed
                    row(outcome.title, outcome.path, outcome.detail, outcome.size, isDone ? "checkmark.circle" : "xmark.octagon")
                }
            }
        }
        HStack {
            Spacer()
            MeoButton(title: "Fechar") { dismiss() }.keyboardShortcut(.defaultAction)
        }
    }

    private func row(_ title: String, _ path: String, _ detail: String, _ size: Int64, _ symbol: String) -> some View {
        HStack(spacing: Spacing.md) {
            Image(systemName: symbol).foregroundStyle(palette.primary).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.bodyStrong).lineLimit(1).truncationMode(.middle)
                Text(path.hasPrefix("/") ? "\(path.shortPath)" : "Gerenciado pelo Xcode").font(.caption).foregroundStyle(palette.inkMuted).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(palette.inkMuted).lineLimit(2)
            }
            Spacer(minLength: Spacing.md)
            Text(size.bytes).font(.bodyStrong).monospacedDigit()
        }
        .padding(.vertical, Spacing.sm)
    }
}
