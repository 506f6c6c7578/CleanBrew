import AppKit

@MainActor
final class ServiceProvider: NSObject {
    private let state: AppState

    init(state: AppState) {
        self.state = state
    }

    @objc func uninstallApplication(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let url = Self.files(in: pasteboard).first else { return }
        Task { await state.uninstallApplication(at: url) }
    }

    @objc func removeMetadata(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let files = Self.files(in: pasteboard)
        guard !files.isEmpty else { return }
        Task { await state.prepareForSharing(files) }
    }

    @objc func extractArchives(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let files = Self.files(in: pasteboard)
        guard !files.isEmpty else { return }
        Task { await state.openArchives(files) }
    }

    @objc func compressFiles(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let files = Self.files(in: pasteboard)
        guard !files.isEmpty else { return }
        state.prepareArchive(of: files)
    }

    static func files(in pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }
}
