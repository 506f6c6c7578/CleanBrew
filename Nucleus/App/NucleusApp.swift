import AppKit
import NucleusCore
import SwiftUI

@main
struct NucleusApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var orphans = OrphansModel()
    @State private var caches = CachesModel()
    @State private var developerCaches = DeveloperCachesModel()
    @State private var projects = ProjectArtifactsModel()
    @State private var largeFiles = LargeFilesModel()
    @State private var launchItems = LaunchItemsModel()

    var body: some Scene {
        let state = delegate.state
        @Bindable var settings = state.settings

        Window("Nucleus", id: WindowIdentifier.main) {
            MainView()
                .environment(state)
                .environment(state.settings)
                .environment(orphans)
                .environment(caches)
                .environment(developerCaches)
                .environment(projects)
                .environment(largeFiles)
                .environment(launchItems)
                .activatesState(state)
                .background { LaunchVeil(delegate: delegate) }
        }
        .defaultSize(width: 1180, height: 890)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("À propos de Nucleus") {
                    state.section = .about
                    state.openMainWindow()
                }
                UpdateCommand(state: state)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Réglages...") { state.section = .settings }
                    .keyboardShortcut(",")
            }
            CommandGroup(after: .textEditing) {
                Button("Rechercher partout...") { state.isSearching = true }
                    .keyboardShortcut("k")
            }
            CommandGroup(after: .toolbar) {
                Button("Actualiser") { Task { await state.refresh() } }
                    .keyboardShortcut("r")
                    .disabled(state.isLoading)
            }
            CommandGroup(replacing: .help) {
                Button("Aide de Nucleus") {
                    state.section = .help
                    state.openMainWindow()
                }
                .keyboardShortcut("?")
                Button("Commandes du terminal") {
                    state.show(HelpTab.terminal)
                    state.openMainWindow()
                }
            }
        }

        Window("Nouveautés", id: WindowIdentifier.releaseNotes) {
            ReleaseNotesView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 760, height: 680)
        .opensOnRequestOnly()

        MenuBarExtra(isInserted: $settings.watchesRemovals) {
            MenuBarContent()
                .environment(state)
        } label: {
            HStack {
                Image(systemName: "atom").accessibilityLabel("Nucleus")
                if !state.removedApplications.isEmpty { Text(state.removedApplications.count, format: .number) }
            }
            .activatesState(state)
        }
    }
}

private struct UpdateCommand: View {
    let state: AppState

    var body: some View {
        Button("Rechercher les mises à jour...") {
            state.section = .about
            state.openMainWindow()
            state.updates.check()
        }
        .disabled(!state.updates.canCheck)
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    let state: AppState
    private(set) var isLaunching = true

    override init() {
        PreferencesMigration.fromCleanBrew.run()
        state = AppState()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        isLaunching = false
        let resumesInMenuBar = state.updates.takeMenuBarResumption()
        let startsInMenuBar = state.settings.watchesRemovals && (isOpenedAtLogin || resumesInMenuBar)
        for window in NSApplication.shared.windows where window.isMainApplicationWindow {
            if startsInMenuBar { window.close() }
            window.alphaValue = 1
        }
        if !startsInMenuBar { state.showUnseenReleaseNotes() }
        state.startUpdates()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !state.settings.watchesRemovals
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        let isMainWindowVisible = sender.windows.contains { $0.isMainApplicationWindow && $0.isVisible }
        if !isMainWindowVisible { state.openMainWindow() }
        return isMainWindowVisible
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard state.isBusy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = String(localized: "Une opération est en cours")
        alert.informativeText = String(localized: "Quitter maintenant peut la laisser inachevée.")
        alert.addButton(withTitle: String(localized: "Continuer l'opération"))
        alert.addButton(withTitle: String(localized: "Quitter quand même"))
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    private var isOpenedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard state.settings.watchesRemovals, (notification.object as? NSWindow)?.isMainApplicationWindow == true else { return }
        NSApplication.shared.setActivationPolicy(.accessory)
    }
}

private struct LaunchVeil: NSViewRepresentable {
    final class VeilView: NSView {
        weak var delegate: AppDelegate?

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if delegate?.isLaunching == true { window?.alphaValue = 0 }
        }
    }

    let delegate: AppDelegate

    func makeNSView(context: Context) -> VeilView {
        let view = VeilView()
        view.delegate = delegate
        return view
    }

    func updateNSView(_ view: VeilView, context: Context) {}
}

private extension NSWindow {
    var isMainApplicationWindow: Bool { identifier?.rawValue.hasPrefix(WindowIdentifier.main) == true }
}

enum WindowIdentifier {
    static let main = "main"
    static let releaseNotes = "release-notes"
}

private extension Scene {
    func opensOnRequestOnly() -> some Scene {
        if #available(macOS 15, *) {
            return defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
        } else {
            return self
        }
    }
}

private struct StateActivation: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    let state: AppState

    func body(content: Content) -> some View {
        content.task {
            await state.activate {
                NSApplication.shared.setActivationPolicy(.regular)
                openWindow(id: WindowIdentifier.main)
                NSApplication.shared.activate()
            }
        }
    }
}

private extension View {
    func activatesState(_ state: AppState) -> some View {
        modifier(StateActivation(state: state))
    }
}
