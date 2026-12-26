import NucleusCore
import SwiftUI

struct TapsView: View {
    @Environment(AppState.self) private var state
    @State private var taps: [BrewTap] = []
    @State private var isLoading = true
    @State private var newTap = ""
    @State private var pendingRemoval: BrewTap?

    var body: some View {
        VStack(spacing: 0) {
            addBar
            Divider()
            if taps.isEmpty, !isLoading {
                EmptyStateView(title: "Aucun dépôt tiers", symbol: "tray", message: "Vos paquets viennent tous des dépôts officiels.")
            } else {
                List(taps, rowContent: row).listStyle(.inset)
            }
        }
        .loading(isLoading ? Activity(title: "Lecture des dépôts...") : nil)
        .task(id: state.console.isRunning) {
            guard !state.console.isRunning else { return }
            await load()
        }
        .confirmationDialog(
            "Retirer \(pendingRemoval?.name ?? "") ?",
            isPresented: Binding { pendingRemoval != nil } set: { if !$0 { pendingRemoval = nil } },
            presenting: pendingRemoval
        ) { tap in
            Button("Retirer", role: .destructive) { state.perform([.untap(tap.name)]) }
            Button("Annuler", role: .cancel) {}
        } message: { tap in
            Text(warning(for: tap))
        }
    }

    private var addBar: some View {
        HStack(spacing: 10) {
            Text("Un dépôt tiers peut exécuter du code sur votre Mac. N'ajoutez que ceux en qui vous avez confiance.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("éditeur/dépôt", text: $newTap)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .frame(width: 220)
                .onSubmit(add)
            Button("Ajouter", action: add).disabled(!BrewAction.isValidTap(newTap) || state.isBusy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func row(for tap: BrewTap) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tap.name).fontWeight(.medium)
                    if tap.isOfficial { Badge(text: "Officiel", color: .safe) }
                }
                if let remote = tap.remote { Text(remote).font(.technical).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(tap.formulae.count + tap.casks.count) paquets").font(.callout).foregroundStyle(.secondary)
            Button("Retirer...") { pendingRemoval = tap }.disabled(state.isBusy)
        }
        .padding(.vertical, 3)
    }

    private func warning(for tap: BrewTap) -> LocalizedStringResource {
        let provided = Set(tap.formulae + tap.casks)
        let installed = (state.inventory.formulae + state.inventory.casks).filter { provided.contains($0.token) }.map(\.name)
        guard !installed.isEmpty else { return "Aucun paquet installé n'en dépend. Vous pourrez l'ajouter à nouveau." }
        return "Homebrew refusera probablement : \(installed.joined(separator: ", ")) en provient."
    }

    private func add() {
        guard BrewAction.isValidTap(newTap), !state.isBusy else { return }
        state.perform([.tap(newTap)])
        newTap = ""
    }

    private func load() async {
        defer { isLoading = false }
        do {
            taps = try await state.brew.taps()
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Dépôts indisponibles")
        }
    }
}
