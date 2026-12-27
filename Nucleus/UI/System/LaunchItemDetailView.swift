import NucleusCore
import SwiftUI

struct LaunchItemDetailView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var configuration: LaunchConfiguration?
    @State private var schedule: LaunchSchedule?
    @State private var isEditable = false
    let item: LaunchItem

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.label).font(.headline)
                    Text(item.file.url.path).font(.technical).foregroundStyle(.secondary).textSelection(.enabled)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                Spacer()
                CopyButton(title: "Copier le contenu", text: configuration?.text ?? "")
            }
            .padding(16)
            Divider()
            Form {
                if let configuration, let schedule {
                    Section("Quand il se lance") {
                        ForEach(schedule.explanations, id: \.self) { Text($0) }
                    }
                    if isEditable {
                        Section {
                            ScheduleEditor(schedule: Binding { schedule } set: { self.schedule = $0 })
                        } header: {
                            Text("Modifier")
                        } footer: {
                            Text("Nucleus garde une copie du fichier et peut annuler ce changement dans l'historique. L'agent redémarre s'il est actif.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section("Contenu du fichier") {
                        ScrollView(.horizontal) {
                            Text(PropertyListHighlighter.highlight(configuration.text)).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
                if isEditable {
                    Button(state.settings.isDryRun ? "Simuler" : "Enregistrer") { Task { await save() } }
                        .prominent()
                        .disabled(schedule == configuration?.schedule || state.isBusy)
                }
            }
            .padding(16)
        }
        .frame(width: 640, height: 620)
        .task { await load() }
    }

    private func load() async {
        do {
            let (configuration, isEditable) = try await Self.read(item, with: state.configuration)
            self.configuration = configuration
            self.isEditable = isEditable
            schedule = configuration.schedule
        } catch {
            dismiss()
            state.report(error)
        }
    }

    private nonisolated static func read(_ item: LaunchItem, with service: ConfigurationService) async throws -> (LaunchConfiguration, Bool) {
        (try service.configuration(of: item), service.canEdit(item))
    }

    private func save() async {
        guard let configuration, let schedule, let updated = configuration.updating(schedule) else { return }
        dismiss()
        await state.performOrSimulate(
            .launchItems, item.label,
            title: "Modification de l'agent...",
            simulation: "Le fichier de \(item.label) serait modifié, puis l'agent rechargé."
        ) { try await state.configuration.replace(configuration, with: updated, of: item, dryRun: false) }
    }
}

private struct ScheduleEditor: View {
    private static let intervals = [60, 300, 900, 1800, 3600, 21600, 43200, 86400]

    @Binding var schedule: LaunchSchedule

    var body: some View {
        Toggle("Lancer à l'ouverture de session", isOn: $schedule.runsAtLoad).tint(.brand)
        Toggle(isOn: Binding { schedule.keepAlive == .always } set: { schedule.keepAlive = $0 ? .always : .never }) {
            Text("Relancer dès qu'il s'arrête")
            if schedule.keepAlive == .conditional { Text("Ce fichier contient des conditions : Nucleus ne les modifie pas.") }
        }
        .tint(.brand)
        .disabled(schedule.keepAlive == .conditional)
        Picker("Répéter", selection: $schedule.interval) {
            Text("Jamais").tag(Int?.none)
            Divider()
            ForEach(choices, id: \.self) { seconds in
                Text(Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide))).tag(Int?.some(seconds))
            }
        }
    }

    private var choices: [Int] { Set(Self.intervals + [schedule.interval].compactMap { $0 }).sorted() }
}

enum PropertyListHighlighter {
    static func highlight(_ text: String) -> AttributedString {
        var isKey = false
        return text.matches(of: #/<!--[\s\S]*?-->|<[^>]*>|[^<]+/#).reduce(into: AttributedString()) { result, match in
            let token = String(match.0)
            var part = AttributedString(token)
            if token.hasPrefix("<!--") || token.hasPrefix("<?") || token.hasPrefix("<!") {
                part.foregroundColor = .secondary
            } else if token.hasPrefix("<") {
                isKey = token == "<key>"
                part.foregroundColor = .secondary
            } else {
                part.foregroundColor = isKey ? .brandSoft : .safe
            }
            result.append(part)
        }
    }
}
