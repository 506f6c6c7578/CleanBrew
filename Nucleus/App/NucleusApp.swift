import AppKit
import NucleusCore
import ServiceManagement
import SwiftUI

@main
struct NucleusApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var models = PageModels()

    var body: some Scene {
        let state = delegate.state
        @Bindable var settings = state.settings

        Window("Nucleus", id: WindowIdentifier.main) {
            MainView()
                .environment(state, models)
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
                Button("Page précédente", action: state.goBack)
                    .keyboardShortcut("[")
                    .disabled(!state.canGoBack)
                Button("Page suivante", action: state.goForward)
                    .keyboardShortcut("]")
                    .disabled(!state.canGoForward)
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
                .environment(state.settings)
        } label: {
            HStack {
                Image(systemName: "atom").accessibilityLabel("Nucleus")
                if !state.removedApplications.isEmpty { Text(state.removedApplications.count, format: .number) }
            }
            .activatesState(state)
        }
        .menuBarExtraStyle(.window)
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
    private let services: ServiceProvider
    private(set) var isLaunching = true
    private var startsReduced = false

    override init() {
        PreferencesMigration.fromCleanBrew.run()
        state = AppState()
        services = ServiceProvider(state: state)
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        state.settings.theme.apply()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        let resumesInMenuBar = state.updates.takeMenuBarResumption()
        startsReduced = resumesInMenuBar || state.settings.opensReducedAtLogin && isOpenedAtLogin
        let windows = NSApplication.shared.windows.filter(\.isMainApplicationWindow)
        if windows.isEmpty {
            if startsReduced, state.settings.watchesRemovals { finishLaunching(with: nil) } else { requestMainWindow() }
        } else {
            windows.forEach(finishLaunching)
        }
        if state.updates.recordLaunch() { state.openReleaseNotes() }
        state.startUpdates()
        NSApplication.shared.servicesProvider = services
        NSUpdateDynamicServices()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        if !files.isEmpty { Task { await state.openArchives(files) } }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !state.settings.watchesRemovals
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let window = sender.windows.first(where: { $0.isMainApplicationWindow && $0.isMiniaturized }) {
            window.deminiaturize(nil)
            return false
        }
        let isMainWindowVisible = sender.windows.contains { $0.isMainApplicationWindow && $0.isVisible }
        if !isMainWindowVisible { state.openMainWindow() }
        return isMainWindowVisible || !state.canOpenMainWindow
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard state.hasUnfinishedWork else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = String(localized: "Une opération est en cours")
        alert.informativeText = String(localized: "Quitter maintenant peut la laisser inachevée.")
        alert.addButton(withTitle: String(localized: "Continuer l'opération"))
        alert.addButton(withTitle: String(localized: "Quitter quand même"))
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    private var isOpenedAtLogin: Bool {
        if let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication,
           event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem { return true }
        return SMAppService.mainApp.status == .enabled && LoginSession.hasJustStarted()
    }

    func finishLaunching(with window: NSWindow?) {
        isLaunching = false
        if startsReduced {
            if state.settings.watchesRemovals {
                window?.close()
                NSApplication.shared.setActivationPolicy(.accessory)
            } else {
                window?.miniaturize(nil)
            }
        }
        window?.alphaValue = 1
    }

    private func requestMainWindow() {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass),
            eventID: AEEventID(kAEReopenApplication),
            targetDescriptor: .currentProcess(),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        _ = try? event.sendEvent(options: .noReply, timeout: TimeInterval(kAEDefaultTimeout))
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

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            Task { [weak delegate] in
                if delegate?.isLaunching == true { delegate?.finishLaunching(with: window) }
            }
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

extension NSWindow {
    var isMainApplicationWindow: Bool { identifier?.rawValue.hasPrefix(WindowIdentifier.main) == true }
    var isReleaseNotesWindow: Bool { identifier?.rawValue.hasPrefix(WindowIdentifier.releaseNotes) == true }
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
            } showReleaseNotes: {
                openWindow(id: WindowIdentifier.releaseNotes)
                Task { NSApplication.shared.windows.first(where: \.isReleaseNotesWindow)?.orderFrontRegardless() }
            }
        }
    }
}

private extension View {
    func activatesState(_ state: AppState) -> some View {
        modifier(StateActivation(state: state))
    }
}
