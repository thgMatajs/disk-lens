import DiskLensCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some View {
        ScrollView {
            Page(title: "Ajustes", subtitle: "Acesso, aparência e pastas que ninguém apaga") { EmptyView() } content: {
                if model.hasFullDiskAccess {
                    Card {
                        HStack {
                            Text("Acesso Total ao Disco").font(.section)
                            Spacer()
                            Badge(text: "Liberado", symbol: "checkmark", tone: .good)
                        }
                    }
                } else {
                    AccessCard()
                }
                Card {
                    HStack {
                        Text("Aparência").font(.section)
                        Spacer()
                        ForEach(Appearance.allCases) { option in
                            Chip(title: option.rawValue, isSelected: appearance == option) { appearance = option }
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        HStack {
                            Text("Pastas protegidas").font(.section)
                            Spacer()
                            MeoButton(title: "Adicionar pasta", symbol: "plus", variant: .tonal, action: addFolder)
                        }
                        Text("Nada dentro delas pode ser limpo por aqui. Chaves, senhas, Mail, Mensagens, Fotos e iCloud já são protegidos sempre.")
                            .foregroundStyle(palette.inkMuted)
                        ForEach(model.protected, id: \.self) { path in
                            HStack {
                                Image(systemName: "lock.shield").foregroundStyle(palette.primary).accessibilityHidden(true)
                                Text(path.shortPath).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                MeoButton(title: "Remover proteção", variant: .ghost) { model.unprotect(path) }
                            }
                        }
                    }
                }
                if let denied = model.result?.denied, !denied.isEmpty {
                    Card {
                        DisclosureGroup("\(denied.count) pastas que o macOS não deixou ler") {
                            LazyVStack(alignment: .leading, spacing: Spacing.xs) {
                                ForEach(denied, id: \.self) { Text($0.shortPath).font(.caption).foregroundStyle(palette.inkMuted) }
                            }
                            .padding(.top, Spacing.sm)
                        }
                    }
                }
            }
            .padding(.bottom, Spacing.xxxl)
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Proteger"
        if panel.runModal() == .OK { panel.urls.forEach { model.protect($0.path) } }
    }
}
