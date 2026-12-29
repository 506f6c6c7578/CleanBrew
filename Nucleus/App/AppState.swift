import AppKit
import NucleusCore
import Observation
import SwiftUI

struct AlertContent: Identifiable {
    let id = UUID()
    let title: Text
    let message: Text

    init(title: LocalizedStringResource, message: LocalizedStringResource) {
        self.title = Text(title)
        self.message = Text(message)
    }

    init(title: LocalizedStringResource, reason: String) {
        self.title = Text(title)
        message = Text(reason)
    }
}

@MainActor
@Observable
final class AppState {
    let settings: SettingsStore
    let console = BrewConsole()
    let updates = UpdateController()

    var section: AppSection
    var packageSearch = ""
    var packageTab = PackageTab.casks
    var servicesTab = ServicesTab.services
    var backupsTab = BackupsTab.snapshots
    var networkTab = NetworkTab.ports
    var extensionsTab = ExtensionsTab.extensions
    var settingsTab = SettingsTab.general
    var helpTab = HelpTab.features
    var environmentTab = EnvironmentTab.path
    var keysTab = KeysTab.ssh
    var activityTab = ActivityTab.history
    var isSearching = false
    var alert: AlertContent?
    var target: ResidualsModel?
    var isShowingAccessGuide = false
    var opensReleaseNotes = false
    var highlightedLaunchItem: LaunchItem.ID?
    private(set) var toasts: [Toast] = []
    private(set) var backgroundWork: [BackgroundWork] = []
    private(set) var history = NavigationHistory()
    private(set) var inventory = BrewInventory.empty
    private(set) var catalog = AppCatalog.empty
    private(set) var applications: [InstalledApp] = []
    private(set) var removedApplications: [InstalledApp] = []
    private(set) var newLaunchItems: Set<LaunchItem.ID> = []
    private(set) var hasFullDiskAccess = false
    private(set) var isLoading = false
    private(set) var activity: Activity?

    @ObservationIgnored let runtime: any ApplicationRuntime = SystemApplicationRuntime()
    @ObservationIgnored let brew: HomebrewService
    @ObservationIgnored let journal: OperationJournal
    @ObservationIgnored let log = ActivityLog(source: .application)
    @ObservationIgnored let launchItems = LaunchItemService()
    @ObservationIgnored let containers = ContainerEngine.allCases.map { ContainerService(engine: $0) }
    @ObservationIgnored let configuration = ConfigurationService()
    @ObservationIgnored let batteryHistory = BatteryHistory()
    @ObservationIgnored let capacityHistory = CapacityHistory()
    @ObservationIgnored let simulators = SimulatorService()
    @ObservationIgnored private let cleaner: SafeCleanerService
    @ObservationIgnored private let uninstaller: UninstallService
    @ObservationIgnored private let discovery = AppDiscoveryService()
    @ObservationIgnored private let permissions = PermissionManager()
    @ObservationIgnored private let notifier = RemovalNotifier()
    @ObservationIgnored private let projectReminder = ProjectReminder()
    @ObservationIgnored private var watchers: [ApplicationWatcher] = []
    @ObservationIgnored private var launchTracker = LaunchItemTracker()
    @ObservationIgnored private var sizeTask: Task<Void, Never>?
    @ObservationIgnored private var showMainWindow: (() -> Void)?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(settings: SettingsStore = SettingsStore()) {
        self.settings = settings
        section = AppSection.allCases.first(where: settings.isVisible) ?? .settings
        brew = HomebrewService()
        journal = OperationJournal(fileURL: OperationJournal.defaultURL())
        cleaner = SafeCleanerService(trash: SystemTrash(), journal: journal)
        uninstaller = UninstallService(
            brew: brew,
            cleaner: cleaner,
            journal: journal,
            launchItems: launchItems,
            runtime: runtime
        )
    }

    var safety: SafetyGuard { SafetyGuard(exclusions: settings.exclusions) }
    var isCleaning: Bool { activity != nil }
    var isBusy: Bool { isCleaning || console.isRunning }
    var storageTabs: [StorageTab] { StorageTab.allCases.filter { $0 != .simulators || simulators != nil } }
    var isBrewInstalled: Bool { brew.executable != nil }

    var needsFullDiskAccess: Bool { !hasFullDiskAccess && !catalog.applications.isEmpty }

    var artifactScanner: ArtifactScanner {
        ArtifactScanner(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess)
    }

    var orphanDetector: OrphanDetector {
        OrphanDetector(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess)
    }

    func activate(showMainWindow: @escaping () -> Void) async {
        guard self.showMainWindow == nil else { return }
        self.showMainWindow = showMainWindow
        notifier.activate { [weak self] subject in self?.openNotification(about: subject) }
        await refresh()
        updateWatcher()
        await recordBattery()
        await recordCapacity()
    }

    func recordBattery() async {
        guard let status = await Self.readBattery() else { return }
        try? await batteryHistory.record(status)
    }

    func recordCapacity() async {
        guard settings.tracksCapacity, let capacity = await Self.readCapacity() else { return }
        try? await capacityHistory.record(capacity)
    }

    func refresh() async {
        if let refreshTask { return await refreshTask.value }
        let task = Task {
            await reload()
            refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    func loadIfNeeded() async {
        if catalog.applications.isEmpty { await refresh() }
    }

    var canOpenMainWindow: Bool { showMainWindow != nil }

    func openMainWindow() {
        showMainWindow?()
        showUnseenReleaseNotes()
    }

    func startUpdates() {
        updates.start { [weak self] in
            self?.canRestartUnattended ?? false
        } notify: { [notifier] version in
            notifier.notifyUpdate(version: version)
        }
    }

    func acceptUpdateOffer() {
        if case .available = updates.offer { openMainWindow() }
        updates.acceptOffer()
    }

    func showUnseenReleaseNotes() {
        if updates.takeUnseenReleaseNotes() { opensReleaseNotes = true }
    }

    func testNotification() async -> Bool {
        guard await notifier.requestAuthorization() else { return false }
        notifier.notifyTest()
        return true
    }

    func updatePermissions() {
        hasFullDiskAccess = permissions.hasFullDiskAccess()
    }

    func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        Task {
            do {
                _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
                NSApplication.shared.terminate(nil)
            } catch {
                report(error)
            }
        }
    }

    func updateWatcher() {
        watchers.forEach { $0.stop() }
        watchers = []
        projectReminder.stop()
        guard settings.watchesRemovals else { return }
        if settings.remindsProjects { projectReminder.start { [weak self] in await self?.remindInactiveProjects() } }
        Task { await notifier.requestAuthorization() }
        let folders = FileSystemLayout.system.applicationDirectories
            + catalog.applications.map { $0.identity.bundleURL.deletingLastPathComponent() }
        launchTracker.acknowledgeAll()
        watchers = [
            ApplicationWatcher(directories: Array(Set(folders.map(\.path))).map { URL(filePath: $0) }) { [weak self] in
                await self?.detectRemovals()
            },
            ApplicationWatcher(directories: LaunchItemService.directories(in: .system).map(\.url)) { [weak self] in
                await self?.detectLaunchItems()
            },
        ]
        watchers.forEach { $0.start() }
    }

    func review(_ app: InstalledApp, isRemoved: Bool) {
        section = .uninstaller
        target = ResidualsModel(app: app, isApplicationRemoved: isRemoved, state: self)
    }

    func showPackage(_ package: BrewPackage) {
        packageSearch = package.token
        packageTab = package.kind == .cask ? .casks : .formulae
        section = .packages
    }

    var page: AppPage {
        switch section {
        case .storage: .storage(settings.storageTab)
        case .backups: .backups(backupsTab)
        case .network: .network(networkTab)
        case .extensions: .extensions(extensionsTab)
        case .packages: .packages(packageTab)
        case .services: .services(servicesTab)
        case .environment: .environment(environmentTab)
        case .keys: .keys(keysTab)
        case .activity: .activity(activityTab)
        case .settings: .settings(settingsTab)
        case .help: .help(helpTab)
        default: .section(section)
        }
    }

    var canGoBack: Bool { !isCleaning && history.canGoBack(isReachable) }
    var canGoForward: Bool { !isCleaning && history.canGoForward(isReachable) }

    func recordPage() {
        history.visit(page)
    }

    func goBack() {
        if let page = history.goBack(isReachable) { show(page) }
    }

    func goForward() {
        if let page = history.goForward(isReachable) { show(page) }
    }

    private func isReachable(_ page: AppPage) -> Bool { settings.isVisible(page.section) }

    func show(_ page: AppPage) {
        switch page {
        case .section: break
        case let .storage(tab): settings.storageTab = tab
        case let .backups(tab): backupsTab = tab
        case let .network(tab): networkTab = tab
        case let .extensions(tab): extensionsTab = tab
        case let .packages(tab): packageTab = tab
        case let .services(tab): servicesTab = tab
        case let .environment(tab): environmentTab = tab
        case let .keys(tab): keysTab = tab
        case let .activity(tab): activityTab = tab
        case let .settings(tab): settingsTab = tab
        case let .help(tab): helpTab = tab
        }
        section = page.section
    }

    func show(_ tab: BackupsTab) {
        backupsTab = tab
        section = .backups
    }

    func show(_ tab: NetworkTab) {
        networkTab = tab
        section = .network
    }

    func show(_ tab: ExtensionsTab) {
        extensionsTab = tab
        section = .extensions
    }

    func show(_ tab: StorageTab) {
        settings.storageTab = tab
        section = .storage
    }

    func show(_ tab: EnvironmentTab) {
        environmentTab = tab
        section = .environment
    }

    func show(_ tab: KeysTab) {
        keysTab = tab
        section = .keys
    }

    func show(_ tab: ActivityTab) {
        activityTab = tab
        section = .activity
    }

    func show(_ tab: HelpTab) {
        helpTab = tab
        section = .help
    }

    func reviewRemoval(_ app: InstalledApp) {
        review(app, isRemoved: true)
        openMainWindow()
    }

    func acknowledgeRemoval(of app: InstalledApp) {
        removedApplications.removeAll { $0.id == app.id }
    }

    func dismissRemoval(of app: InstalledApp) {
        acknowledgeRemoval(of: app)
        if target?.app.id == app.id { target = nil }
    }

    var hiddenWork: [BackgroundWork] { backgroundWork.filter { !$0.isVisible(on: page) } }

    func begin(_ work: BackgroundWork) {
        backgroundWork.append(work)
    }

    func end(_ work: BackgroundWork) {
        backgroundWork.removeAll { $0.id == work.id }
    }

    func open(_ work: BackgroundWork) {
        if work.command != nil { console.isExpanded = true }
        show(work.page)
    }

    func showToast(for outcomes: [CleaningOutcome]) {
        if !outcomes.isEmpty { show(Toast(outcomes: outcomes)) }
    }

    func dismiss(_ toast: Toast) {
        toasts.removeAll { $0.id == toast.id }
    }

    @discardableResult
    func clean(_ files: [CleanableFile], origin: String, refused: [CleaningOutcome] = []) async -> [CleaningOutcome]? {
        let progress = WorkProgress()
        let isDryRun = settings.isDryRun
        let activity = Activity(title: isDryRun ? "Simulation en cours..." : "Mise à la Corbeille...", progress: progress)
        let outcomes = await perform(activity, .cleaning, origin, isSimulation: isDryRun) { log in
            await log.write(refused)
            return try await self.cleaner.clean(
                files, origin: origin, safety: self.safety, dryRun: isDryRun, progress: progress, log: log
            ) + refused
        }
        if let outcomes { showToast(for: outcomes) }
        return outcomes
    }

    func uninstall(_ request: UninstallRequest) async -> [CleaningOutcome]? {
        let console = console
        let title: LocalizedStringResource = settings.isDryRun ? "Simulation en cours..." : "Suppression de \(request.app.displayName)..."
        return await perform(Activity(title: title), .uninstall, request.app.displayName, isSimulation: settings.isDryRun) { log in
            let outcomes = try await self.uninstaller.uninstall(
                request,
                safety: self.safety,
                options: self.settings.cleaningOptions,
                log: log
            ) { line in
                await console.append(line)
                await self.describeActivity(line)
            }
            if !self.settings.isDryRun {
                self.describeActivity(String(localized: "Actualisation de la liste"))
                await self.refreshAfterChange()
            }
            return outcomes
        }
    }

    func restore(_ entry: JournalEntry) async {
        await perform(Activity(title: "Restauration en cours..."), .restore, entry.origin) { log in
            await log.write(entry.sourcePath)
            try await self.cleaner.restore(entry, safety: self.safety)
            self.launchTracker.acknowledgeAll()
            await self.refreshAfterChange()
        }
    }

    func perform(_ actions: [BrewAction]) {
        let commands = actions.compactMap { try? $0.arguments(dryRun: false).joined(separator: " ") }
        runHomebrew(commands.joined(separator: ", "), managesServices: actions.allSatisfy(\.isService)) { brew, dryRun, onLine in
            for action in actions { try await brew.perform(action, dryRun: dryRun, onLine: onLine) }
        }
    }

    func install(_ brewfile: Brewfile) {
        runHomebrew("Brewfile") { brew, dryRun, onLine in try await brew.install(brewfile, dryRun: dryRun, onLine: onLine) }
    }

    @discardableResult
    func performOrSimulate(
        _ category: LogCategory, _ subject: String, title: LocalizedStringResource, simulation: LocalizedStringResource,
        _ operation: () async throws -> Void
    ) async -> Bool {
        guard !settings.isDryRun else {
            await log.record(category, subject, isSimulation: true) { await $0.write(String(localized: simulation)) }
            alert = AlertContent(
                title: "Simulation",
                reason: [String(localized: simulation), String(localized: "Rien n'a été modifié.")].joined(separator: " ")
            )
            return false
        }
        return await perform(Activity(title: title), category, subject) { _ in
            try await operation()
            return true
        } ?? false
    }

    func prune(_ resource: ContainerResource, of service: ContainerService) {
        let dryRun = settings.isDryRun
        startCommand(service.engine.name, .containers, service.engine.name, isSimulation: dryRun) { onLine in
            try await service.prune(resource, dryRun: dryRun, onLine: onLine)
        }
    }

    func track<Result: Sendable>(
        _ category: LogCategory, _ subject: String, isSimulation: Bool = false, failure title: LocalizedStringResource = "Opération impossible",
        _ operation: (LogOperation) async throws -> Result
    ) async -> Result? {
        do {
            return try await log.record(category, subject, isSimulation: isSimulation, operation)
        } catch {
            show(error, title: title)
            return nil
        }
    }

    func report(_ error: any Error, title: LocalizedStringResource = "Opération impossible") {
        show(error, title: title)
        Task { [log] in await log.record(error, subject: String(localized: title)) }
    }

    private var canRestartUnattended: Bool {
        NSApplication.shared.isInMenuBar && !isBusy && !isLoading && removedApplications.isEmpty
    }

    private nonisolated static func readBattery() async -> BatteryStatus? { .current() }

    private nonisolated static func readCapacity() async -> VolumeCapacity? { .current() }

    private func show(_ toast: Toast) {
        toasts.append(toast)
    }

    private func show(_ error: any Error, title: LocalizedStringResource) {
        alert = AlertContent(title: title, reason: error.localizedDescription)
    }

    private func startCommand(
        _ name: String, _ category: LogCategory, _ subject: String, isSimulation: Bool,
        _ operation: @escaping @MainActor (@escaping @Sendable (String) async -> Void) async throws -> Void
    ) {
        let work = BackgroundWork(page: page, command: name)
        console.start { [console, log] in
            self.begin(work)
            defer { self.end(work) }
            do {
                try await log.record(category, subject, isSimulation: isSimulation) { log in
                    try await operation { line in
                        await log.write(line)
                        await console.append(line)
                    }
                }
                self.announceEnd(of: work, Toast(message: String(localized: "\(name) : commande terminée")))
            } catch {
                if !(error is CancellationError) { self.announceEnd(of: work, Toast(message: error.localizedDescription, isProblem: true)) }
                throw error
            }
        }
    }

    private func announceEnd(of work: BackgroundWork, _ toast: Toast) {
        if !work.isVisible(on: page) { show(toast) }
    }

    private func runHomebrew(
        _ subject: String,
        managesServices: Bool = false,
        _ operation: @escaping @Sendable (HomebrewService, Bool, @escaping @Sendable (String) async -> Void) async throws -> Void
    ) {
        let dryRun = settings.isDryRun
        startCommand("Homebrew", .homebrew, subject, isSimulation: dryRun) { [brew] onLine in
            defer {
                if managesServices { self.launchTracker.acknowledgeAll() }
                Task { await self.refreshAfterChange() }
            }
            try await operation(brew, dryRun, onLine)
        }
    }

    private func refreshAfterChange() async {
        await refreshTask?.value
        await refresh()
    }

    private func describeActivity(_ detail: String) {
        activity?.detail = detail
    }

    @discardableResult
    private func perform<Result: Sendable>(
        _ activity: Activity,
        _ category: LogCategory,
        _ subject: String,
        isSimulation: Bool = false,
        _ operation: @MainActor (LogOperation) async throws -> Result
    ) async -> Result? {
        guard !isCleaning else { return nil }
        self.activity = activity
        defer {
            self.activity = nil
            forgetRemovedLaunchItems()
        }
        return await track(category, subject, isSimulation: isSimulation, operation)
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        updatePermissions()
        if isBrewInstalled {
            do { inventory = try await brew.inventory() } catch { report(error, title: "Inventaire Homebrew indisponible") }
        }
        catalog = await discovery.catalog(brew: inventory)
        let knownSizes = Dictionary(applications.map { ($0.id, $0) }) { first, _ in first }
        applications = catalog.applications.map { app in
            var app = app
            if let known = knownSizes[app.id], known.version == app.version { app.size = known.size }
            return app
        }
        removedApplications.removeAll { removed in catalog.applications.contains { $0.id == removed.id } }
        measureApplications()
    }

    private func measureApplications() {
        sizeTask?.cancel()
        let pending = applications.filter { $0.size == nil }.map(\.identity.bundleURL)
        sizeTask = Task { [weak self] in
            for url in pending {
                let size = await Task.detached(priority: .utility) { FileInspector.size(of: url) }.value
                guard !Task.isCancelled, let self else { return }
                guard let index = applications.firstIndex(where: { $0.id == url.path }) else { continue }
                applications[index].size = size
            }
        }
    }

    private func detectRemovals() async {
        guard !isBusy else { return }
        let removed = ApplicationWatcher.removedApplications(among: catalog.applications, runtime: runtime)
        await refresh()
        for app in removed where !removedApplications.contains(where: { $0.id == app.id }) {
            removedApplications.append(app)
            notifier.notifyRemoval(of: app.identity.displayName)
        }
    }

    private func remindInactiveProjects() async {
        guard settings.remindsProjects, !isBusy, ProjectReminder.isDue(since: settings.lastProjectReminder) else { return }
        settings.lastProjectReminder = .now
        let size = await ProjectReminder.inactiveProjects(safety: safety).map(\.size).reduce(0, +)
        if size > 0 { notifier.notifyInactiveProjects(size: size) }
    }

    private func forgetRemovedLaunchItems() {
        launchTracker.forgetRemoved()
        newLaunchItems = newLaunchItems.filter(FileInspector.exists)
    }

    private func detectLaunchItems() async {
        forgetRemovedLaunchItems()
        let added = launchTracker.takeAdded()
        newLaunchItems.subtract(added)
        guard !added.isEmpty else { return }
        if !isBusy { await refresh() }
        let items = await launchItems.items(safety: safety, index: catalog.index).filter { added.contains($0.id) }
        newLaunchItems.formUnion(items.map(\.id))
        items.forEach(notifier.notifyLaunchItem)
    }

    private func openNotification(about subject: RemovalNotifier.Subject) {
        switch subject {
        case .removal:
            if let app = removedApplications.first { return reviewRemoval(app) }
        case let .launchItem(id):
            highlightedLaunchItem = id
            section = .launchItems
        case .projects:
            show(.projects)
        case .general:
            break
        }
        openMainWindow()
    }
}
