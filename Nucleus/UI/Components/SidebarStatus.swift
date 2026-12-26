import NucleusCore
import SwiftUI

struct SidebarStatus: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        VStack(spacing: 8) {
            if let offer = state.updates.offer {
                StatusCard(
                    title: offer.title,
                    message: offer.message,
                    symbol: "arrow.down.circle.fill",
                    color: .safe,
                    actionTitle: offer.actionTitle,
                    action: state.updates.acceptOffer
                )
                .appears(from: .bottom)
            }
            if settings.isDryRun {
                StatusCard(
                    title: "Mode simulation",
                    message: "Rien ne sera supprimé.",
                    symbol: "eye.fill",
                    color: .brandSoft,
                    actionTitle: "Désactiver"
                ) { settings.isDryRun = false }
                    .appears(from: .bottom)
            }
            if state.needsFullDiskAccess {
                StatusCard(
                    title: "Accès au disque limité",
                    message: "Les conteneurs d'apps ne peuvent pas être nettoyés.",
                    symbol: "lock.fill",
                    color: .caution,
                    actionTitle: "Autoriser..."
                ) { state.isShowingAccessGuide = true }
                    .appears(from: .bottom)
            }
        }
        .animates([state.updates.offer != nil, settings.isDryRun, state.needsFullDiskAccess])
        .padding(10)
    }
}

extension UpdateController.Offer {
    var title: String {
        switch self {
        case let .available(version): "Nucleus \(version) disponible"
        case let .ready(version): "Nucleus \(version) prête"
        }
    }

    var message: String {
        switch self {
        case .available: "Consultez les nouveautés avant de l'installer."
        case .ready: "Elle s'installera au redémarrage."
        }
    }

    var actionTitle: String {
        switch self {
        case .available: "Voir..."
        case .ready: "Redémarrer"
        }
    }

    var menuTitle: String {
        switch self {
        case let .available(version): "Installer Nucleus \(version)..."
        case let .ready(version): "Redémarrer pour installer Nucleus \(version)"
        }
    }
}

private struct StatusCard: View {
    let title: String
    let message: String
    let symbol: String
    let color: Color
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text(title).font(.callout.weight(.medium))
            } icon: {
                Image(systemName: symbol).foregroundStyle(color)
            }
            Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            Button(actionTitle, action: action).controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .card()
    }
}
