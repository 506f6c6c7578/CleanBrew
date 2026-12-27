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
}
