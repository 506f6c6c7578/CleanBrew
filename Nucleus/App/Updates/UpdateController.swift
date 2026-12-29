import AppKit
import Observation
import Sparkle

@MainActor
@Observable
final class UpdateController: NSObject {
    enum Offer: Equatable {
        case available(version: String)
        case ready(version: String)
    }

    private enum Key {
        static let launchedVersion = "launchedVersion"
        static let lastUpdateCheck = "SULastCheckTime"
        static let resumesInMenuBar = "resumesInMenuBar"
    }

    private static let unattendedCheckInterval: Duration = .seconds(30)

    static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    let presenter = UpdatePresenter()
    private(set) var canCheck = false
    private(set) var lastCheck: Date?
    private(set) var isAvailable = false
    private var readyVersion: String?
    var checksAutomatically = false {
        didSet { if checksAutomatically != oldValue { updater.automaticallyChecksForUpdates = checksAutomatically } }
    }
    var installsAutomatically = false {
        didSet { if installsAutomatically != oldValue { updater.automaticallyDownloadsUpdates = installsAutomatically } }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let version: String?
    @ObservationIgnored private var isUnattended: @MainActor () -> Bool = { false }
    @ObservationIgnored private var notify: @MainActor (String) -> Void = { _ in }
    @ObservationIgnored private var isLaunchCheck = false
    @ObservationIgnored private var installAndRelaunch: (() -> Void)?
    @ObservationIgnored private var unattendedInstallation: Task<Void, Never>?
    @ObservationIgnored private var availability: NSKeyValueObservation?
    @ObservationIgnored private lazy var updater = SPUUpdater(
        hostBundle: .main,
        applicationBundle: .main,
        userDriver: presenter,
        delegate: self
    )

    init(defaults: UserDefaults = .standard, version: String? = UpdateController.currentVersion) {
        self.defaults = defaults
        self.version = version
    }

    var offer: Offer? {
        if let readyVersion { return .ready(version: readyVersion) }
        guard let proposal = presenter.proposal, !presenter.isPresented else { return nil }
        return .available(version: proposal.notes.version)
    }

    func start(isUnattended: @escaping @MainActor () -> Bool, notify: @escaping @MainActor (String) -> Void) {
        guard !isAvailable, isConfigured, (try? updater.start()) != nil else { return }
        self.isUnattended = isUnattended
        self.notify = notify
        isAvailable = true
        checksAutomatically = updater.automaticallyChecksForUpdates
        installsAutomatically = updater.automaticallyDownloadsUpdates
        lastCheck = updater.lastUpdateCheckDate
        availability = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            MainActor.assumeIsolated { self?.canCheck = change.newValue ?? false }
        }
        presenter.presentsScheduledUpdate = { [weak self] in self?.presentsScheduledUpdate(version: $0) ?? false }
        if checksAutomatically {
            isLaunchCheck = true
            updater.checkForUpdatesInBackground()
        }
    }

    func check() {
        updater.checkForUpdates()
    }

    func acceptOffer() {
        switch offer {
        case .available: presenter.isPresented = true
        case .ready: installAndRelaunch?()
        case nil: break
        }
    }

    func takeMenuBarResumption() -> Bool {
        defer { defaults.removeObject(forKey: Key.resumesInMenuBar) }
        return defaults.bool(forKey: Key.resumesInMenuBar)
    }

    func recordLaunch() -> Bool {
        guard let version else { return false }
        defer { defaults.set(version, forKey: Key.launchedVersion) }
        guard let previous = defaults.string(forKey: Key.launchedVersion) else { return defaults.object(forKey: Key.lastUpdateCheck) != nil }
        return previous.compare(version, options: .numeric) == .orderedAscending
    }

    private var isConfigured: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)?.isEmpty == false
    }

    private func presentsScheduledUpdate(version: String) -> Bool {
        guard NSApplication.shared.isInMenuBar else { return isLaunchCheck }
        notify(version)
        return false
    }

    private func installWhenUnattended() {
        unattendedInstallation?.cancel()
        unattendedInstallation = Task { [weak self] in
            while (try? await Task.sleep(for: Self.unattendedCheckInterval, tolerance: .seconds(10))) != nil {
                guard let self else { return }
                guard installsAutomatically, isUnattended() else { continue }
                defaults.set(true, forKey: Key.resumesInMenuBar)
                installAndRelaunch?()
                return
            }
        }
    }
}

extension UpdateController: SPUUpdaterDelegate {
    func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        installAndRelaunch = immediateInstallHandler
        readyVersion = item.displayVersionString
        installWhenUnattended()
        return true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        isLaunchCheck = false
        lastCheck = updater.lastUpdateCheckDate
    }
}

extension NSApplication {
    var isInMenuBar: Bool { activationPolicy() == .accessory }
}
