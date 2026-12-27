import AppKit
import Observation
import Sparkle

struct UpdateProposal {
    enum Step: Equatable {
        case found
        case downloading(progress: Double?)
        case preparing
        case installing
        case failed(message: String)
    }

    let notes: ReleaseNotes
    var step = Step.found
}

@MainActor
@Observable
final class UpdatePresenter: NSObject {
    enum Search: Equatable {
        case idle
        case running
        case upToDate
        case failed(message: String)
    }

    private(set) var search = Search.idle
    private(set) var proposal: UpdateProposal?
    var isPresented = false

    @ObservationIgnored var presentsScheduledUpdate: @MainActor (String) -> Bool = { _ in false }
    @ObservationIgnored private var reply: ((SPUUserUpdateChoice) -> Void)?
    @ObservationIgnored private var cancelDownload: (() -> Void)?
    @ObservationIgnored private var acknowledgeFailure: (() -> Void)?
    @ObservationIgnored private var expectedLength: UInt64 = 0
    @ObservationIgnored private var receivedLength: UInt64 = 0

    func install() {
        proposal?.step = .preparing
        answer(.install)
    }

    func postpone() {
        answer(.dismiss)
    }

    func skip() {
        answer(.skip)
    }

    func cancel() {
        cancelDownload?()
        cancelDownload = nil
    }

    func closeFailure() {
        acknowledgeFailure?()
        acknowledgeFailure = nil
    }

    private func message(for error: any Error) -> String {
        let signatureErrors = [SUError.signatureError, .validationError].map { Int($0.rawValue) }
        let causes = sequence(first: error as NSError) { $0.userInfo[NSUnderlyingErrorKey] as? NSError }
        guard causes.contains(where: { $0.domain == SUSparkleErrorDomain && signatureErrors.contains($0.code) }) else {
            return error.localizedDescription
        }
        return String(localized: "La signature de la mise à jour est invalide. Par sécurité, rien n'a été installé.")
    }

    private func answer(_ choice: SPUUserUpdateChoice) {
        let reply = reply
        self.reply = nil
        reply?(choice)
    }
}

extension UpdatePresenter: SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        search = .running
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        search = .idle
        guard !appcastItem.isInformationOnlyUpdate else { return reply(.dismiss) }
        let version = appcastItem.displayVersionString
        self.reply = reply
        proposal = UpdateProposal(notes: ReleaseNotes(version: version, markdown: appcastItem.itemDescription ?? ""))
        isPresented = state.userInitiated || presentsScheduledUpdate(version)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        let error = error as NSError
        let reason = (error.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)
            .flatMap { SPUNoUpdateFoundReason(rawValue: $0.int32Value) }
        switch reason {
        case .onLatestVersion, .onNewerThanLatestVersion: search = .upToDate
        default: search = .failed(message: error.localizedRecoverySuggestion ?? error.localizedDescription)
        }
        acknowledgement()
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        guard proposal != nil else {
            search = .failed(message: message(for: error))
            return acknowledgement()
        }
        acknowledgeFailure = acknowledgement
        proposal?.step = .failed(message: message(for: error))
        isPresented = true
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        cancelDownload = cancellation
        expectedLength = 0
        receivedLength = 0
        proposal?.step = .downloading(progress: nil)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expectedLength = expectedContentLength
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        receivedLength += length
        guard expectedLength > 0 else { return }
        proposal?.step = .downloading(progress: min(Double(receivedLength) / Double(expectedLength), 1))
    }

    func showDownloadDidStartExtractingUpdate() {
        cancelDownload = nil
        proposal?.step = .preparing
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        proposal?.step = .installing
        for window in NSApplication.shared.windows where window.isSheet {
            window.preventsApplicationTerminationWhenModal = false
        }
        reply(.install)
    }

    func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {
        proposal?.step = .installing
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func showUpdateInFocus() {
        isPresented = proposal != nil
    }

    func dismissUpdateInstallation() {
        if search == .running { search = .idle }
        isPresented = false
        proposal = nil
        reply = nil
        cancelDownload = nil
        acknowledgeFailure = nil
    }
}
