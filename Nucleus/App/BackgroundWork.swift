import NucleusCore
import SwiftUI

@MainActor
struct BackgroundWork: Identifiable {
    let id = UUID()
    let page: AppPage
    var command: String?
    var progress: WorkProgress?

    var title: Text { command.map { Text(verbatim: $0) } ?? Text(page.title) }

    func isVisible(on page: AppPage) -> Bool {
        command == nil ? page == self.page : page.showsConsole
    }

    func showsResult(on page: AppPage) -> Bool {
        isVisible(on: page) || command == nil && page == .storage(.summary) && self.page.section == .storage
    }

    func scanResult(isFailure: Bool = false) -> Toast {
        let title = String(localized: page.title)
        return Toast(
            message: isFailure ? String(localized: "\(title) : analyse impossible") : String(localized: "\(title) : analyse terminée"),
            isProblem: isFailure
        )
    }
}
