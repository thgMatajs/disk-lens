import DiskLensCore
import SwiftUI

struct MeoButton: View {
    enum Variant { case primary, tonal, outline, ghost, danger }

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false
    let title: String
    var symbol: String?
    var variant: Variant = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.sm) {
                if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
                Text(title).font(.bodyStrong).lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, Spacing.lg)
            .frame(height: 34)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(variant == .outline ? palette.outline : .clear))
            .brightness(isHovering && isEnabled ? 0.04 : 0)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .onHover { isHovering = $0 }
    }

    private var foreground: Color {
        switch variant {
        case .primary: palette.onPrimary
        case .tonal: palette.onPrimaryContainer
        case .outline: palette.ink
        case .ghost: palette.primary
        case .danger: palette.onError
        }
    }

    private var background: Color {
        switch variant {
        case .primary: palette.primary
        case .tonal: palette.primaryContainer
        case .danger: palette.error
        case .outline, .ghost: .clear
        }
    }
}

struct Card<Content: View>: View {
    @Environment(\.palette) private var palette
    var padding: CGFloat = Spacing.xl
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.large, style: .continuous).strokeBorder(palette.outline.opacity(0.45)))
    }
}

struct Page<Trailing: View, Content: View>: View {
    @Environment(\.palette) private var palette
    let title: String
    let subtitle: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(title).font(.pageTitle).accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(.bodyText).foregroundStyle(palette.inkMuted).lineLimit(2)
                }
                Spacer()
                trailing
            }
            content
        }
        .padding(.horizontal, Spacing.xxxl)
        .padding(.top, Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct Chip: View {
    @Environment(\.palette) private var palette
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.captionStrong)
                .foregroundStyle(isSelected ? palette.onPrimaryContainer : palette.inkMuted)
                .padding(.horizontal, Spacing.md)
                .frame(height: 28)
                .background(isSelected ? palette.primaryContainer : palette.surfaceHigh, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// State label: always an icon with text, so it never depends on color alone.
struct Badge: View {
    enum Tone { case good, warning, danger, neutral }

    @Environment(\.palette) private var palette
    let text: String
    let symbol: String
    let tone: Tone

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
            Text(text)
        }
        .font(.captionStrong)
        .foregroundStyle(colors.0)
        .padding(.horizontal, Spacing.sm)
        .frame(height: 22)
        .background(colors.1, in: Capsule())
        .fixedSize()
    }

    private var colors: (Color, Color) {
        switch tone {
        case .good: (palette.onSuccessContainer, palette.successContainer)
        case .warning: (palette.onWarningContainer, palette.warningContainer)
        case .danger: (palette.onErrorContainer, palette.errorContainer)
        case .neutral: (palette.inkMuted, palette.surfaceHigh)
        }
    }
}

extension Badge {
    init(risk: Risk) {
        switch risk {
        case .regenerates: self.init(text: risk.rawValue, symbol: "arrow.clockwise", tone: .good)
        case .confirm: self.init(text: risk.rawValue, symbol: "exclamationmark.triangle", tone: .warning)
        case .keep: self.init(text: risk.rawValue, symbol: "eye", tone: .neutral)
        }
    }
}

struct SizeBar: View {
    @Environment(\.palette) private var palette
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: 4)
                .fill(palette.series[0])
                .frame(width: max(2, proxy.size.width * min(1, max(0, fraction))))
        }
        .frame(height: 6)
        .background(palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}

struct Hatch: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, size in
            var path = Path()
            for x in stride(from: -size.height, to: size.width, by: 6) {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
            }
            context.stroke(path, with: .color(palette.inkMuted.opacity(0.55)), lineWidth: 1.5)
        }
        .background(palette.surfaceHigh)
    }
}

struct EmptyState: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(palette.primary).accessibilityHidden(true)
            Text(title).font(.section)
            Text(message).foregroundStyle(palette.inkMuted).multilineTextAlignment(.center).frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Spacing.xxxl)
    }
}

struct SelectionBox: View {
    @Environment(\.palette) private var palette
    let isOn: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "checkmark.square.fill" : "square")
                .font(.system(size: 17))
                .foregroundStyle(isOn ? palette.primary : palette.inkMuted)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "Selecionado" : "Não selecionado")
    }
}

/// Bottom bar shared by every screen where something can be selected for removal.
struct SelectionBar: View {
    @Environment(\.palette) private var palette
    let count: Int
    let size: Int64
    let clear: () -> Void
    let review: () -> Void

    var body: some View {
        if count > 0 {
            HStack(spacing: Spacing.md) {
                Text(size.bytes).font(.section)
                Text(count == 1 ? "1 item selecionado" : "\(count) itens selecionados").foregroundStyle(palette.inkMuted)
                Spacer()
                MeoButton(title: "Limpar seleção", variant: .ghost, action: clear)
                MeoButton(title: "Conferir e limpar", symbol: "checklist", action: review)
            }
            .padding(.horizontal, Spacing.xl)
            .padding(.vertical, Spacing.md)
            .background(palette.card, in: RoundedRectangle(cornerRadius: Radius.large))
            .overlay(RoundedRectangle(cornerRadius: Radius.large).strokeBorder(palette.outline))
            .padding(.bottom, Spacing.lg)
        }
    }
}

struct PathMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let path: String

    func body(content: Content) -> some View {
        content.contextMenu {
            if path.hasPrefix("/") {
                Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                Button("Copiar caminho") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(path, forType: .string)
                }
                Divider()
                Button("Proteger contra limpeza") { model.protect(path) }
            }
        }
    }
}

extension View {
    func pathMenu(_ path: String) -> some View { modifier(PathMenu(path: path)) }
}

extension String {
    /// Shows the home folder as "~", as Terminal does.
    var shortPath: String {
        let home = NSHomeDirectory()
        return self == home || hasPrefix(home + "/") ? "~" + dropFirst(home.count) : self
    }
}

extension Date {
    var relative: String { formatted(.relative(presentation: .named).locale(Locale(identifier: "pt_BR"))) }
    var dayAndTime: String { formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "pt_BR"))) }
}
