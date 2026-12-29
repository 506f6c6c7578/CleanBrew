import NucleusCore
import SwiftUI

enum HelpTab: String, CaseIterable, Identifiable {
    case features
    case terminal
    case shortcuts

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .features: "Fonctionnalités"
        case .terminal: "Commandes du terminal"
        case .shortcuts: "Raccourcis clavier"
        }
    }
}

struct HelpView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: HelpTab.allCases, selection: $state.helpTab, title: \.title) { EmptyView() }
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
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Section { FeatureRow(section: .overview) }
        ForEach(AppSectionGroup.allCases) { group in
            let sections = group.sections.filter(settings.isVisible)
            if !sections.isEmpty {
                Section {
                    ForEach(sections, content: FeatureRow.init)
                } header: {
                    Text(group.title)
                }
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
            Section {
                ForEach(purpose.commands) { command in
                    TerminalRow(
                        code: "\(CommandLineCommand.program) \(command.signature)",
                        summary: command.summary,
                        copiedText: "\(CommandLineCommand.program) \(command.rawValue)"
                    )
                }
            } header: {
                Text(purpose.title)
            }
        }
        ForEach(CommandLineOption.Scope.allCases) { scope in
            Section {
                ForEach(scope.options) { option in
                    TerminalRow(code: option.rawValue, summary: option.summary, copiedText: option.rawValue)
                }
            } header: {
                Text(scope.title)
            } footer: {
                if scope == .action { HelpNote(CommandLineOption.note) }
            }
        }
    }
}

private struct TerminalRow: View {
    let code: String
    let summary: LocalizedStringResource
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
    let text: LocalizedStringResource

    init(_ text: LocalizedStringResource) {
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
    private static let shortcuts: [(action: LocalizedStringResource, keys: [String])] = [
        ("Rechercher une section, une application ou un paquet", ["⌘", "K"]),
        ("Actualiser les applications et Homebrew", ["⌘", "R"]),
        ("Revenir à la page précédente", ["⌘", "["]),
        ("Aller à la page suivante", ["⌘", "]"]),
        ("Ouvrir les réglages", ["⌘", ","]),
        ("Ouvrir cette aide", ["⌘", "?"]),
    ]

    var body: some View {
        Section {
            ForEach(Self.shortcuts, id: \.keys) { shortcut in
                LabeledContent { KeyCaps(keys: shortcut.keys) } label: { Text(shortcut.action) }
            }
        }
    }
}
