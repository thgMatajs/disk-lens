import DiskLensCore
import SwiftUI

struct CleanupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var filter: Risk?

    private var visible: [CleanupItem] { model.items.filter { filter == nil || $0.risk == filter } }
    private var selected: [CleanupItem] { model.items.filter { model.selection.contains($0.id) } }

    var body: some View {
        Page(title: "Limpeza", subtitle: "Cada item diz quanto ocupa e o que você perde ao apagar") {
            MeoButton(title: "Selecionar o que regenera", symbol: "checkmark.circle", variant: .tonal) {
                model.selection.formUnion(model.items.filter { $0.risk == .regenerates && $0.action != .none }.map(\.id))
            }
        } content: {
            HStack(spacing: Spacing.sm) {
                Chip(title: "Tudo · \(model.items.filter { $0.risk != .keep }.totalSize.bytes)", isSelected: filter == nil) { filter = nil }
                ForEach(Risk.allCases, id: \.self) { risk in
                    Chip(title: "\(risk.rawValue) · \(model.items.filter { $0.risk == risk }.totalSize.bytes)", isSelected: filter == risk) { filter = risk }
                }
            }
            if model.isAnalyzing {
                ProgressView("Procurando o que dá para limpar…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                EmptyState(symbol: "checkmark.seal", title: "Nada para limpar aqui", message: "Nenhum item conhecido passa de 50 MB neste filtro.")
            } else {
                ScrollView {
                    LazyVStack(spacing: Spacing.lg) {
                        ForEach(groups, id: \.0) { category, items in CategoryCard(category: category, items: items) }
                    }
                    .padding(.bottom, Spacing.xxl)
                }
                SelectionBar(count: selected.count, size: selected.totalSize) { model.selection = [] } review: { model.ask(toRemove: selected) }
            }
        }
    }

    private var groups: [(CleanupCategory, [CleanupItem])] {
        Dictionary(grouping: visible, by: \.category).map { ($0.key, $0.value) }.sorted { $0.1.totalSize > $1.1.totalSize }
    }
}

private struct CategoryCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var showsAll = false
    let category: CleanupCategory
    let items: [CleanupItem]

    private var selectable: [CleanupItem] { items.filter { $0.action != .none } }

    var body: some View {
        Card(padding: Spacing.lg) {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                HStack(spacing: Spacing.md) {
                    if selectable.isEmpty {
                        Color.clear.frame(width: 28, height: 28)
                    } else {
                        let all = selectable.allSatisfy { model.selection.contains($0.id) }
                        SelectionBox(isOn: all, label: "Selecionar \(category.rawValue)") {
                            if all { model.selection.subtract(selectable.map(\.id)) } else { model.selection.formUnion(selectable.map(\.id)) }
                        }
                    }
                    Image(systemName: category.symbol).foregroundStyle(palette.primary).frame(width: 20).accessibilityHidden(true)
                    Text(category.rawValue).font(.section)
                    Spacer()
                    Text(items.totalSize.bytes).font(.section).monospacedDigit()
                }
                ForEach(showsAll ? items : Array(items.prefix(6))) { row($0) }
                if items.count > 6 {
                    MeoButton(title: showsAll ? "Mostrar menos" : "Mostrar mais \(items.count - 6)", variant: .ghost) { showsAll.toggle() }
                }
            }
        }
    }

    private func row(_ item: CleanupItem) -> some View {
        HStack(spacing: Spacing.md) {
            if item.action == .none {
                Color.clear.frame(width: 28, height: 28)
            } else {
                SelectionBox(isOn: model.selection.contains(item.id), label: item.title) { model.selection.formSymmetricDifference([item.id]) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.bodyStrong).lineLimit(1).truncationMode(.middle)
                Text(item.cost).font(.caption).foregroundStyle(palette.inkMuted).lineLimit(1)
            }
            .help(item.path.shortPath)
            Spacer(minLength: Spacing.md)
            Badge(risk: item.risk)
            Text(item.size.bytes).font(.bodyStrong).monospacedDigit().frame(width: 84, alignment: .trailing)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .pathMenu(item.path)
    }
}

struct WorktreesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var filter: Worktree.Status?

    private var linked: [Worktree] { model.worktrees.filter { !$0.isMain } }
    private var visible: [Worktree] { linked.filter { filter == nil || $0.status == filter } }
    private var selected: [Worktree] { linked.filter { model.selectedWorktrees.contains($0.id) } }

    var body: some View {
        Page(title: "Worktrees", subtitle: "\(linked.count) em \(Set(linked.map(\.gitDirectory)).count) repositórios. Remover a pasta mantém a branch") {
            HStack {
                if model.isCheckingPullRequests { ProgressView().controlSize(.small) }
                MeoButton(title: "Consultar PRs no GitHub", symbol: "arrow.triangle.pull", variant: .tonal) { Task { await model.checkPullRequests() } }
                    .disabled(model.isCheckingPullRequests)
                    .help("Usa o seu login do gh para saber quais branches já foram mergeadas")
            }
        } content: {
            HStack(spacing: Spacing.sm) {
                Chip(title: "Todas · \(linked.count)", isSelected: filter == nil) { filter = nil }
                ForEach([Worktree.Status.ready, .review, .blocked, .missing], id: \.self) { status in
                    Chip(title: "\(status.rawValue) · \(linked.filter { $0.status == status }.count)", isSelected: filter == status) { filter = status }
                }
                Spacer()
                let ready = linked.filter { $0.status == .ready }
                if !ready.isEmpty {
                    MeoButton(title: "Selecionar as prontas", variant: .ghost) { model.selectedWorktrees.formUnion(ready.map(\.id)) }
                }
            }
            if model.isAnalyzing {
                ProgressView("Perguntando ao git…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                EmptyState(symbol: "arrow.triangle.branch", title: "Nenhuma worktree neste filtro", message: "Consulte os PRs para separar as que já foram mergeadas.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { worktree in
                            row(worktree)
                            Divider().overlay(palette.outline.opacity(0.4))
                        }
                    }
                    .padding(.bottom, Spacing.xxl)
                }
                SelectionBar(count: selected.count, size: selected.reduce(0) { $0 + $1.size }) { model.selectedWorktrees = [] } review: {
                    model.ask(toRemove: selected.map(model.item(for:)))
                }
            }
        }
    }

    private func row(_ worktree: Worktree) -> some View {
        let canSelect = worktree.status == .ready || worktree.status == .review
        return HStack(spacing: Spacing.md) {
            SelectionBox(isOn: model.selectedWorktrees.contains(worktree.id), label: worktree.name) {
                model.selectedWorktrees.formSymmetricDifference([worktree.id])
            }
            .disabled(!canSelect)
            .opacity(canSelect ? 1 : 0.3)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.sm) {
                    Text(worktree.name).font(.bodyStrong).lineLimit(1)
                    Text(worktree.repositoryName).font(.caption).foregroundStyle(palette.inkMuted).lineLimit(1)
                }
                Text(worktree.reason).font(.caption).foregroundStyle(palette.inkMuted).lineLimit(1)
            }
            .help(([worktree.path.shortPath, worktree.branch ?? "sem branch"] + worktree.changes.prefix(12)).joined(separator: "\n"))
            Spacer(minLength: Spacing.md)
            if let pullRequest = worktree.pullRequest, let url = URL(string: pullRequest.url) {
                Link("#\(String(pullRequest.number))", destination: url).font(.captionStrong)
            }
            if let date = worktree.lastCommit {
                Text(date.relative).font(.caption).foregroundStyle(palette.inkMuted).frame(width: 100, alignment: .trailing)
            }
            badge(worktree.status).frame(width: 178, alignment: .trailing)
            Text(worktree.size > 0 ? worktree.size.bytes : "< 1 MB").font(.bodyStrong).monospacedDigit().frame(width: 84, alignment: .trailing)
        }
        .frame(height: 52)
        .contentShape(Rectangle())
        .pathMenu(worktree.path)
    }

    private func badge(_ status: Worktree.Status) -> Badge {
        switch status {
        case .ready: Badge(text: status.rawValue, symbol: "checkmark", tone: .good)
        case .review: Badge(text: status.rawValue, symbol: "eye", tone: .warning)
        case .blocked: Badge(text: status.rawValue, symbol: "exclamationmark.octagon", tone: .danger)
        case .main, .missing: Badge(text: status.rawValue, symbol: "questionmark.folder", tone: .neutral)
        }
    }
}

struct LargeFilesView: View {
    private enum Order: String, CaseIterable { case size = "Maiores", age = "Mais antigos" }

    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var order = Order.size
    @State private var search = ""

    var body: some View {
        let _ = model.treeVersion
        let files = sorted(model.result.map { Insights.largeFiles(in: $0.root) } ?? [])
        let selected = files.filter { model.selectedFiles.contains($0.path) }
        Page(title: "Arquivos grandes", subtitle: "\(files.count) arquivos acima de 100 MB, \(files.reduce(0) { $0 + $1.total }.bytes) no total") {
            TextField("Filtrar por nome ou pasta", text: $search).textFieldStyle(.roundedBorder).frame(width: 240)
        } content: {
            HStack(spacing: Spacing.sm) {
                ForEach(Order.allCases, id: \.self) { option in Chip(title: option.rawValue, isSelected: order == option) { order = option } }
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(files.filter { search.isEmpty || $0.path.localizedCaseInsensitiveContains(search) }) { file in
                        row(file)
                        Divider().overlay(palette.outline.opacity(0.4))
                    }
                }
                .padding(.bottom, Spacing.xxl)
            }
            SelectionBar(count: selected.count, size: selected.reduce(0) { $0 + $1.total }) { model.selectedFiles = [] } review: {
                model.ask(toRemove: selected.map(model.item(for:)))
            }
        }
    }

    private func sorted(_ files: [DirNode]) -> [DirNode] {
        order == .size ? files : files.sorted { $0.newestChange < $1.newestChange }
    }

    private func row(_ file: DirNode) -> some View {
        let path = file.path
        let refusal = model.refusal(for: path)
        let removable = refusal == nil
        return HStack(spacing: Spacing.md) {
            SelectionBox(isOn: model.selectedFiles.contains(path), label: file.name) { model.selectedFiles.formSymmetricDifference([path]) }
                .disabled(!removable)
                .opacity(removable ? 1 : 0.3)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).font(.bodyStrong).lineLimit(1).truncationMode(.middle)
                Text((path as NSString).deletingLastPathComponent.shortPath).font(.caption).foregroundStyle(palette.inkMuted).lineLimit(1).truncationMode(.middle)
            }
            .help(refusal ?? path.shortPath)
            Spacer(minLength: Spacing.md)
            if let modified = file.modified {
                Text(modified.relative).font(.caption).foregroundStyle(palette.inkMuted).frame(width: 110, alignment: .trailing)
            }
            Text(file.total.bytes).font(.bodyStrong).monospacedDigit().frame(width: 84, alignment: .trailing)
        }
        .frame(height: 52)
        .contentShape(Rectangle())
        .pathMenu(path)
    }
}
