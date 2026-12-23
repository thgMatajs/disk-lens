import DiskLensCore
import SwiftUI

struct ExplorerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var search = ""

    var body: some View {
        let _ = model.treeVersion
        if let root = model.result?.root, let node = root.node(at: model.explorerPath) ?? root.node(at: NSHomeDirectory()) {
            Page(title: node.parent == nil ? "Disco" : node.name, subtitle: summary(node)) {
                TextField("Filtrar nesta pasta", text: $search).textFieldStyle(.roundedBorder).frame(width: 200)
            } content: {
                Breadcrumbs(node: node) { open($0) }
                if node.isDenied {
                    EmptyState(symbol: "lock", title: "O macOS não deixou ler esta pasta", message: "Libere o Acesso Total ao Disco nos Ajustes para ver o que há aqui.")
                } else {
                    Treemap(nodes: node.children, total: node.total) { open($0) }.frame(height: 250)
                    list(node)
                }
            }
        }
    }

    private func summary(_ node: DirNode) -> String {
        let changed = node.modified.map { ", última alteração \($0.relative)" } ?? ""
        return "\(node.total.bytes) em \(node.fileCount.formatted()) arquivos\(changed)"
    }

    private func list(_ node: DirNode) -> some View {
        let visible = search.isEmpty ? node.children : node.children.filter { $0.name.localizedCaseInsensitiveContains(search) }
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(visible) { child in
                    ExplorerRow(node: child, fraction: Double(child.total) / Double(max(1, node.total))) { open(child) }
                    Divider().overlay(palette.outline.opacity(0.4))
                }
                let small = node.looseBytes + node.prunedBytes
                if small > 0, search.isEmpty {
                    HStack {
                        Text("Arquivos e pastas pequenos").foregroundStyle(palette.inkMuted)
                        Spacer()
                        Text(small.bytes).foregroundStyle(palette.inkMuted).monospacedDigit()
                    }
                    .padding(.horizontal, Spacing.md)
                    .frame(height: 44)
                }
            }
            .padding(.bottom, Spacing.xxl)
        }
    }

    private func open(_ node: DirNode) {
        guard !node.isFile else { return }
        search = ""
        model.explorerPath = node.path
    }
}

private struct ExplorerRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var isHovering = false
    let node: DirNode
    let fraction: Double
    let open: () -> Void

    var body: some View {
        HStack(spacing: Spacing.md) {
            Button(action: open) {
                HStack(spacing: Spacing.md) {
                    Image(systemName: node.isDenied ? "lock" : node.isFile ? "doc" : "folder")
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: Spacing.md)
                    if let modified = node.modified {
                        Text(modified.relative).font(.caption).foregroundStyle(palette.inkMuted).frame(width: 110, alignment: .trailing)
                    }
                    SizeBar(fraction: fraction).frame(width: 120)
                    Text(node.isDenied ? "Bloqueada" : node.total.bytes).font(.bodyStrong).monospacedDigit().frame(width: 84, alignment: .trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            let refusal = model.refusal(for: node.path)
            let removable = refusal == nil
            Button { model.ask(toRemove: [model.item(for: node)]) } label: {
                Image(systemName: removable ? "trash" : "lock.shield").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.inkMuted)
            .disabled(!removable)
            .opacity(removable ? 1 : 0.4)
            .help(refusal ?? "Conferir e limpar")
            .accessibilityLabel(removable ? "Limpar \(node.name)" : "\(node.name): \(refusal ?? "")")
        }
        .padding(.horizontal, Spacing.md)
        .frame(height: 44)
        .background(isHovering ? palette.surfaceLow : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
        .onHover { isHovering = $0 }
        .pathMenu(node.path)
    }
}

private struct Breadcrumbs: View {
    @Environment(\.palette) private var palette
    let node: DirNode
    let open: (DirNode) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.xs) {
                ForEach(node.ancestors) { ancestor in
                    if ancestor.parent != nil {
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(palette.inkMuted).accessibilityHidden(true)
                    }
                    Chip(title: ancestor.parent == nil ? "Disco" : ancestor.name, isSelected: ancestor === node) { open(ancestor) }
                }
            }
        }
        .frame(height: 28)
    }
}

struct Treemap: View {
    @Environment(\.palette) private var palette
    @State private var hovered: ObjectIdentifier?
    let nodes: [DirNode]
    let total: Int64
    let open: (DirNode) -> Void

    var body: some View {
        GeometryReader { proxy in
            let shown = Array(nodes.filter { $0.total > 0 }.prefix(40))
            let rects = TreemapLayout.squarify(shown.map { Double($0.total) }, in: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(shown, rects)), id: \.0.id) { node, rect in cell(node, rect) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium))
    }

    private func cell(_ node: DirNode, _ rect: CGRect) -> some View {
        let isHovered = hovered == node.id
        let share = Double(node.total) / Double(max(1, total))
        return Button { open(node) } label: {
            RoundedRectangle(cornerRadius: 4)
                .fill(node.isFile ? palette.surfaceHighest : palette.primaryContainer)
                .overlay(alignment: .topLeading) {
                    if rect.width > 76, rect.height > 40 {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(node.name).font(.captionStrong).lineLimit(1).truncationMode(.middle)
                            Text(node.total.bytes).font(.caption)
                        }
                        .foregroundStyle(node.isFile ? palette.ink : palette.onPrimaryContainer)
                        .padding(Spacing.sm)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isHovered ? palette.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .frame(width: max(0, rect.width - 2), height: max(0, rect.height - 2))
        .offset(x: rect.minX, y: rect.minY)
        .onHover { hovered = $0 ? node.id : nil }
        .help("\(node.name): \(node.total.bytes), \(share.formatted(.percent.precision(.fractionLength(0)))) desta pasta")
        .accessibilityLabel("\(node.name), \(node.total.bytes)")
    }
}

enum TreemapLayout {
    /// Squarified treemap: areas are proportional to values and cells stay close to square.
    static func squarify(_ values: [Double], in bounds: CGRect) -> [CGRect] {
        let sum = values.reduce(0, +)
        guard sum > 0, bounds.width > 0, bounds.height > 0 else { return [] }
        let scale = bounds.width * bounds.height / sum
        let areas = values.map { $0 * scale }
        var rects: [CGRect] = []
        var free = bounds
        var start = 0
        while start < areas.count {
            let side = min(free.width, free.height)
            var end = start + 1
            while end < areas.count, worst(areas[start...end], side) <= worst(areas[start..<end], side) { end += 1 }
            let row = areas[start..<end]
            let thickness = row.reduce(0, +) / side
            var offset: CGFloat = 0
            for area in row {
                let length = area / thickness
                rects.append(free.width >= free.height
                    ? CGRect(x: free.minX, y: free.minY + offset, width: thickness, height: length)
                    : CGRect(x: free.minX + offset, y: free.minY, width: length, height: thickness))
                offset += length
            }
            if free.width >= free.height {
                free = CGRect(x: free.minX + thickness, y: free.minY, width: max(0.001, free.width - thickness), height: free.height)
            } else {
                free = CGRect(x: free.minX, y: free.minY + thickness, width: free.width, height: max(0.001, free.height - thickness))
            }
            start = end
        }
        return rects
    }

    private static func worst(_ row: ArraySlice<Double>, _ side: CGFloat) -> Double {
        let sum = row.reduce(0, +)
        guard let largest = row.max(), let smallest = row.min(), smallest > 0 else { return .infinity }
        return max(side * side * largest / (sum * sum), sum * sum / (side * side * smallest))
    }
}
