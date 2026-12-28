import NucleusCore
import SwiftUI

struct KeyboardCleaningView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(KeyboardCleaningModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var isAllowed = PermissionManager.hasAccessibility

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Passez un chiffon sur le clavier, le trackpad et l'écran sans rien taper ni ouvrir par accident.") { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    launcher
                    CardSection(title: "Pendant le nettoyage", items: CleaningEffect.allCases) { effect in
                        CardRow(symbol: effect.symbol, color: effect.color, title: String(localized: effect.title), detail: String(localized: effect.detail)) {
                            EmptyView()
                        }
                    }
                    CardSection(title: "Pour terminer", items: CleaningEnd.allCases) { end in
                        CardRow(symbol: end.symbol, color: .brandSoft, title: String(localized: end.title), detail: String(localized: end.detail)) {
                            switch end {
                            case .gesture: KeyCaps(keys: ["⌘", "esc"])
                            case .limit: limitPicker
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task {
            while !Task.isCancelled {
                isAllowed = PermissionManager.hasAccessibility
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var launcher: some View {
        HStack(spacing: 14) {
            if isAllowed {
                SymbolTile(symbol: "keyboard", length: 48)
            } else {
                AppIcon(url: Bundle.main.bundleURL, length: 48)
                    .draggable(Bundle.main.bundleURL)
                    .help("Glissez cette icône dans la liste des réglages")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(isAllowed ? "Prêt pour le nettoyage" : "Autorisation nécessaire").font(.title3.weight(.semibold))
                Text(
                    isAllowed
                        ? "Vos applications restent ouvertes et vos tâches en cours continuent."
                        : "Dans Réglages Système > Confidentialité et sécurité > Accessibilité, activez Nucleus. S'il est absent de la liste, glissez-y l'icône ci-contre."
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if isAllowed {
                Button("Commencer") { model.start(state) }.prominent().controlSize(.large).disabled(model.isCleaning)
            } else {
                Button("Autoriser...", action: requestAccess).prominent().controlSize(.large)
            }
        }
        .padding(16)
        .card()
        .animates(isAllowed)
    }

    private func requestAccess() {
        PermissionManager.requestAccessibility()
        PrivacyPermission.accessibility.settingsURL.map { openURL($0) }
    }

    private var limitPicker: some View {
        @Bindable var settings = settings

        return Picker("Arrêt automatique", selection: $settings.keyboardCleaningLimit) {
            ForEach(KeyboardCleaningLimit.allCases) { limit in
                Text(limit.duration, format: .units(allowed: [.minutes], width: .wide)).tag(limit)
            }
        }
        .labelsHidden()
        .fixedSize()
    }
}

private enum CleaningEffect: CaseIterable, Identifiable {
    case input
    case screens
    case powerButton

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .input: "Clavier, trackpad et souris bloqués"
        case .screens: "Écrans noirs"
        case .powerButton: "Touch ID et bouton d'alimentation toujours actifs"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .input: "Ceux de votre Mac comme ceux que vous avez branchés ou connectés en Bluetooth."
        case .screens: "Tous vos écrans deviennent noirs, pour mieux voir les traces, et ne se mettent pas en veille."
        case .powerButton: "macOS ne permet pas de les bloquer. Si un appui verrouille votre Mac, le nettoyage s'arrête pour vous laisser ouvrir votre session."
        }
    }

    var symbol: String {
        switch self {
        case .input: "keyboard"
        case .screens: "display"
        case .powerButton: "touchid"
        }
    }

    var color: Color { self == .powerButton ? .caution : .brandSoft }
}

private enum CleaningEnd: CaseIterable, Identifiable {
    case gesture
    case limit

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .gesture: "Maintenir deux touches"
        case .limit: "Arrêt automatique"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .gesture: "Gardez ⌘ et esc enfoncées pendant \(UnlockGesture.duration.formatted(.units(width: .wide))), sans toucher d'autre touche. Un cercle montre l'avancée."
        case .limit: "Tout se débloque après ce délai, même si vous ne faites rien."
        }
    }

    var symbol: String {
        switch self {
        case .gesture: "lock.open"
        case .limit: "timer"
        }
    }
}
