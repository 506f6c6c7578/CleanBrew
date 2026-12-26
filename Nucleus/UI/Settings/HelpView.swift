import NucleusCore
import SwiftUI

enum HelpTab: String, CaseIterable, Identifiable {
    case features = "Fonctionnalités"
    case terminal = "Commandes du terminal"
    case shortcuts = "Raccourcis clavier"

    var id: Self { self }
}

struct HelpView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: HelpTab.allCases, selection: $state.helpTab, title: \.rawValue) { EmptyView() }
            Form {
                switch state.helpTab {
                case .features: FeaturesHelp()
                case .terminal: TerminalHelp()
                case .shortcuts: ShortcutsHelp()
                }
            }
            .formStyle(.grouped)
            .id(state.helpTab)
            .slides(along: .horizontal, position: state.helpTab.position)
        }
    }
}

private struct FeaturesHelp: View {
    var body: some View {
        ForEach(AppSectionGroup.allCases) { group in
            Section(group.rawValue) {
                ForEach(group.sections, content: FeatureRow.init)
            }
        }
        Section("Nucleus") {
            FeatureRow(section: .settings)
        }
    }
}

private struct FeatureRow: View {
    @Environment(AppState.self) private var state
    let section: AppSection

    var body: some View {
        Button { state.section = section } label: {
            HStack(spacing: 12) {
                Image(systemName: section.symbol)
                    .foregroundStyle(.brandSoft)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title)
                    Text(section.summary).font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ouvre cette section")
    }
}

private struct TerminalHelp: View {
    var body: some View {
        if CommandLineToolRow.isAvailable {
            Section {
                CommandLineToolRow()
            } footer: {
                HelpNote("Nucleus ajoute un lien dans un dossier où le terminal cherche déjà ses commandes. Votre PATH et vos fichiers de configuration ne changent pas.")
            }
        }
        ForEach(CommandLineCommand.Purpose.allCases) { purpose in
            Section(purpose.rawValue) {
                ForEach(purpose.commands) { command in
                    TerminalRow(
                        code: "\(CommandLineCommand.program) \(command.signature)",
                        summary: command.summary,
                        copiedText: "\(CommandLineCommand.program) \(command.rawValue)"
                    )
                }
            }
        }
        Section {
            ForEach(CommandLineOption.allCases) { option in
                TerminalRow(code: option.rawValue, summary: option.summary, copiedText: option.rawValue)
            }
        } header: {
            Text(CommandLineOption.title)
        } footer: {
            HelpNote(CommandLineOption.note)
        }
    }
}

private struct TerminalRow: View {
    let code: String
    let summary: String
    let copiedText: String

    var body: some View {
        LabeledContent {
            CopyButton(title: "Copier \(copiedText)", text: copiedText)
        } label: {
            Text(code).font(.body.monospaced()).textSelection(.enabled)
            Text(summary)
        }
    }
}

private struct HelpNote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
    }
}

private struct ShortcutsHelp: View {
    private static let shortcuts = [
        ("Rechercher une section, une application ou un paquet", ["⌘", "K"]),
        ("Actualiser les applications et Homebrew", ["⌘", "R"]),
        ("Ouvrir les réglages", ["⌘", ","]),
        ("Ouvrir cette aide", ["⌘", "?"]),
    ]

    var body: some View {
        Section {
            ForEach(Self.shortcuts, id: \.0) { action, keys in
                LabeledContent(action) { KeyCaps(keys: keys) }
            }
        }
    }
}
