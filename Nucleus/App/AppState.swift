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
    let overview = ScanModel<Review>(page: .section(.overview))
    let metadata = MetadataModel()
    let archives = ArchivesModel()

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
    var highlightedLaunchItem: LaunchItem.ID?
    private(set) var toasts: [Toast] = []
    private(set) var backgroundWork: [BackgroundWork] = []
    private(set) var history = NavigationHistory()
    private(set) var inventory = BrewInventory.empty
    private(set) var lastHomebrewUpdate: Date?
    private(set) var catalog = AppCatalog.empty
    private(set) var applications: [InstalledApp] = []
    private(set) var removedApplications: [InstalledApp] = []
    private(set) var newLaunchItems: Set<LaunchItem.ID> = []
    private(set) var recovery: SpaceRecovery?
    private(set) var hasFullDiskAccess = false
    private(set) var isLoading = false
    private(set) var activity: Activity?

    @ObservationIgnored let layout: FileSystemLayout
    @ObservationIgnored let runtime: any ApplicationRuntime
    @ObservationIgnored let brew: HomebrewService
    @ObservationIgnored let journal: OperationJournal
    @ObservationIgnored let log: ActivityLog
    @ObservationIgnored let launchItems = LaunchItemService()
    @ObservationIgnored let containers = ContainerEngine.allCases.map { ContainerService(engine: $0) }
    @ObservationIgnored let configuration: ConfigurationService
    @ObservationIgnored let batteryHistory: BatteryHistory
    @ObservationIgnored let capacityHistory: CapacityHistory
    @ObservationIgnored let simulators = SimulatorService()
    @ObservationIgnored private let cleaner: SafeCleanerService
    @ObservationIgnored private let uninstaller: UninstallService
    @ObservationIgnored private let discovery: AppDiscoveryService
    @ObservationIgnored private let permissions: PermissionManager
    @ObservationIgnored private let notifier = RemovalNotifier()
    @ObservationIgnored private let projectReminder = PeriodicTask(name: "projects", interval: ProjectReminder.checkInterval)
    @ObservationIgnored private let scheduledReview = PeriodicTask(name: "review", interval: CheckSchedule.checkInterval)
    @ObservationIgnored private let packageCheck = PeriodicTask(name: "packages", interval: CheckSchedule.checkInterval)
    @ObservationIgnored private var lastFailedPackageCheck: Date?
    @ObservationIgnored private var watchers: [ApplicationWatcher] = []
    @ObservationIgnored private var launchTracker: LaunchItemTracker
    @ObservationIgnored private var sizeTask: Task<Void, Never>?
    @ObservationIgnored private var showMainWindow: (() -> Void)?
    @ObservationIgnored private var opensWhenActivated = false
    @ObservationIgnored private var showReleaseNotes: (() -> Void)?
    @ObservationIgnored private var opensReleaseNotesWhenActivated = false
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(
        settings: SettingsStore = SettingsStore(), layout: FileSystemLayout = .system, brew: HomebrewService = HomebrewService(),
        runtime: any ApplicationRuntime = SystemApplicationRuntime(), trash: (any Trashing)? = nil
    ) {
        self.settings = settings
        self.layout = layout
        self.brew = brew
        self.runtime = runtime
        section = AppSection.allCases.first(where: settings.isVisible) ?? .settings
        log = ActivityLog(source: .application, layout: layout)
        configuration = ConfigurationService(layout: layout)
        batteryHistory = BatteryHistory(layout: layout)
        capacityHistory = CapacityHistory(layout: layout)
        discovery = AppDiscoveryService(layout: layout)
        permissions = PermissionManager(layout: layout)
        launchTracker = LaunchItemTracker(layout: layout)
        journal = OperationJournal(fileURL: OperationJournal.defaultURL(layout: layout))
        cleaner = SafeCleanerService(trash: trash ?? SystemTrash(layout: layout), journal: journal)
        uninstaller = UninstallService(
            brew: brew,
            cleaner: cleaner,
            journal: journal,
            launchItems: launchItems,
            runtime: runtime
        )
    }

    var safety: SafetyGuard { SafetyGuard(layout: layout, exclusions: settings.exclusions) }
    var isCleaning: Bool { activity != nil }
    var isBusy: Bool { isCleaning || console.isRunning }
    var hasUnfinishedWork: Bool { isBusy || archives.isWorking }
    var storageTabs: [StorageTab] { StorageTab.allCases.filter { $0 != .simulators || simulators != nil } }
    var isBrewInstalled: Bool { brew.executable != nil }
    var isPackageListStale: Bool { PeriodicTask.isDue(since: lastHomebrewUpdate, every: CheckSchedule.staleAge) }

    var findings: (new: [ReviewFinding], known: [ReviewFinding]) {
        settings.ignoredFindings.split((overview.value?.findings ?? []).filter { settings.isVisible($0.subject.page.section) })
    }

    var needsFullDiskAccess: Bool { !hasFullDiskAccess && !catalog.applications.isEmpty }

    var artifactScanner: ArtifactScanner {
        ArtifactScanner(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess)
    }

    var orphanDetector: OrphanDetector {
        OrphanDetector(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess)
    }

    func activate(showMainWindow: @escaping () -> Void, showReleaseNotes: @escaping () -> Void) async {
        guard self.showMainWindow == nil else { return }
        self.showMainWindow = showMainWindow
        self.showReleaseNotes = showReleaseNotes
        if opensWhenActivated { openMainWindow() }
        if opensReleaseNotesWhenActivated { openReleaseNotes() }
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
        guard let showMainWindow else { return opensWhenActivated = true }
        showMainWindow()
    }

    func openReleaseNotes() {
        guard let showReleaseNotes else { return opensReleaseNotesWhenActivated = true }
        showReleaseNotes()
    }

    func uninstallApplication(at url: URL) async {
        section = .uninstaller
        openMainWindow()
        await loadIfNeeded()
        if application(at: url) == nil { await refresh() }
        guard let app = application(at: url) else {
            alert = AlertContent(
                title: "Application non prise en charge",
                message: "\(url.deletingPathExtension().lastPathComponent) n'est pas dans la liste du désinstalleur. Les applications de macOS et celles rangées hors des dossiers Applications n'y figurent pas."
            )
            return
        }
        review(app, isRemoved: false)
    }

    func prepareForSharing(_ files: [URL]) async {
        section = .metadata
        openMainWindow()
        await metadata.add(files, self)
    }

    func openArchives(_ urls: [URL]) async {
        section = .archives
        openMainWindow()
        await archives.open(urls, self)
    }

    func prepareArchive(of urls: [URL]) {
        section = .archives
        openMainWindow()
        archives.prepareArchive(of: urls)
    }

    private func application(at url: URL) -> InstalledApp? {
        let path = FileInspector.canonicalPath(url.path) ?? url.path
        return applications.first { $0.id == path }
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
        scheduledReview.stop()
        packageCheck.stop()
        guard settings.watchesRemovals else { return }
        if settings.reviewSchedule != .never { scheduledReview.start { [weak self] in await self?.reviewOnSchedule() } }
        if settings.packageSchedule != .never, isBrewInstalled {
            packageCheck.start { [weak self] in await self?.checkPackagesOnSchedule() }
        }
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

    func end(_ work: BackgroundWork, with result: Toast? = nil) {
        backgroundWork.removeAll { $0.id == work.id }
        guard var result, !work.showsResult(on: page) else { return }
        result.work = work
        toasts.removeAll { $0.work?.page == work.page && $0.message == result.message }
        show(result)
    }

    func open(_ work: BackgroundWork) {
        if work.command != nil { console.isExpanded = true }
        show(work.page)
    }

    func showToast(for outcomes: [CleaningOutcome], sizes: [String: Int64] = [:]) {
        if !outcomes.isEmpty { show(Toast(outcomes: outcomes, sizes: sizes)) }
    }

    func open(_ toast: Toast) {
        guard let work = toast.work else { return }
        dismiss(toast)
        open(work)
    }

    func dismiss(_ toast: Toast) {
        toasts.removeAll { $0.id == toast.id }
    }

    @discardableResult
    func clean(
        _ files: [CleanableFile], sizes: [String: Int64] = [:], origin: String, refused: [CleaningOutcome] = []
    ) async -> [CleaningOutcome]? {
        let capacity = await Self.readCapacity()
        let progress = WorkProgress()
        let isDryRun = settings.isDryRun
        let activity = Activity(title: isDryRun ? "Simulation en cours..." : "Mise à la Corbeille...", progress: progress)
        let outcomes = await perform(activity, .cleaning, origin, isSimulation: isDryRun) { log in
            await log.write(refused)
            return try await self.cleaner.clean(
                files, origin: origin, safety: self.safety, dryRun: isDryRun, progress: progress, log: log
            ) + refused
        }
        if let outcomes {
            showToast(for: outcomes, sizes: sizes)
            await rememberRecovery(outcomes, sizes: sizes, since: capacity)
        }
        return outcomes
    }

    func forgetRecovery() {
        recovery = nil
    }

    func recoveryBalance() async -> SpaceRecovery.Balance? {
        guard let recovery, let capacity = await Self.readCapacity() else { return nil }
        return await recovery.balance(entries: journal.entries(), free: capacity.free)
    }

    private func rememberRecovery(_ outcomes: [CleaningOutcome], sizes: [String: Int64], since capacity: VolumeCapacity?) async {
        guard let capacity,
              let next = await SpaceRecovery(outcomes: outcomes, sizes: sizes, entries: journal.entries(), freeBefore: capacity.free)
        else { return }
        let isPending = await recoveryBalance().map { $0.inTrash > 0 } ?? false
        recovery = isPending ? recovery?.merging(next) : next
    }

    func uninstall(_ request: UninstallRequest, sizes: [String: Int64] = [:]) async -> [CleaningOutcome]? {
        let capacity = await Self.readCapacity()
        let console = console
        let title: LocalizedStringResource = settings.isDryRun ? "Simulation en cours..." : "Suppression de \(request.app.displayName)..."
        let outcomes = await perform(Activity(title: title), .uninstall, request.app.displayName, isSimulation: settings.isDryRun) { log in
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
        if let outcomes { await rememberRecovery(outcomes, sizes: sizes, since: capacity) }
        return outcomes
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
        } catch is CancellationError {
            return nil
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
        NSApplication.shared.isInMenuBar && !hasUnfinishedWork && !isLoading && removedApplications.isEmpty
    }

    private nonisolated static func readBattery() async -> BatteryStatus? { .current() }

    private nonisolated static func readCapacity() async -> VolumeCapacity? { .current() }

    private func show(_ toast: Toast) {
        toasts.append(toast)
    }

    private func show(_ error: any Error, title: LocalizedStringResource) {
        alert = AlertContent(title: title, reason: error.localizedDescription)
    }

    @discardableResult
    private func startCommand(
        _ name: String, _ category: LogCategory, _ subject: String, isSimulation: Bool, scheduledOn scheduledPage: AppPage? = nil,
        _ operation: @escaping @MainActor (@escaping @Sendable (String) async -> Void) async throws -> Void
    ) -> Task<Bool, Never>? {
        let work = BackgroundWork(page: scheduledPage ?? page, command: name)
        let isScheduled = scheduledPage != nil
        return console.start(inBackground: isScheduled) { [console, log] in
            self.begin(work)
            do {
                try await log.record(category, subject, isSimulation: isSimulation) { log in
                    try await operation { line in
                        await log.write(line)
                        await console.append(line)
                    }
                }
                self.end(work, with: isScheduled ? nil : Toast(message: String(localized: "\(name) : commande terminée")))
            } catch {
                self.end(work, with: error is CancellationError ? nil : Toast(message: error.localizedDescription, isProblem: true))
                throw error
            }
        }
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
            lastHomebrewUpdate = await brew.lastUpdate()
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
        guard settings.remindsProjects, !isBusy,
              PeriodicTask.isDue(since: settings.lastProjectReminder, every: ProjectReminder.period) else { return }
        settings.lastProjectReminder = .now
        let size = await ProjectReminder.inactiveProjects(safety: safety).map(\.size).reduce(0, +)
        if size > 0 { notifier.notifyInactiveProjects(size: size) }
    }

    func reviewOnSchedule(now: Date = .now) async {
        guard let period = settings.reviewSchedule.period, !isBusy, !overview.isScanning,
              PeriodicTask.isDue(since: settings.lastReview, every: period, now: now) else { return }
        let seen = settings.seenFindings
        await overview.scan(self)
        let findings = Self.unseen(findings.new, since: seen)
        if !findings.isEmpty { notifier.notifyFindings(findings) }
    }

    func checkPackagesOnSchedule(now: Date = .now) async {
        guard let period = settings.packageSchedule.period, isBrewInstalled, !settings.isDryRun, !isBusy,
              PeriodicTask.isDue(since: settings.lastPackageCheck, every: period, now: now),
              PeriodicTask.isDue(since: lastFailedPackageCheck, every: CheckSchedule.retryInterval, now: now) else { return }
        let command = startCommand(
            "Homebrew", .homebrew, String(localized: "Recherche planifiée"), isSimulation: false, scheduledOn: .packages(.updates)
        ) { [brew] onLine in try await brew.perform(.update, onLine: onLine) }
        guard let command else { return }
        if await command.value {
            settings.lastPackageCheck = now
            lastFailedPackageCheck = nil
        } else {
            lastFailedPackageCheck = now
        }
        await refreshAfterChange()
        let names = settings.announce(ReviewService.packageFindings(inventory)).flatMap(\.items).map(\.name)
        if !names.isEmpty { notifier.notifyPackageUpdates(names) }
    }

    static func unseen(_ findings: [ReviewFinding], since seen: ReviewMemory?) -> [ReviewFinding] {
        guard let seen else { return [] }
        return seen.split(findings).new.filter { $0.severity <= .attention }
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
        case .review:
            section = .overview
        case .packages:
            show(.packages(.updates))
        case .general:
            break
        }
        openMainWindow()
    }
}
