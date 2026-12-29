import AppKit
import NucleusCore
import SwiftUI

struct GlobalSearchView: View {
    private struct Match: Identifiable {
        enum Icon {
            case symbol(String)
            case application(URL)
        }

        let id: String
        let title: String
        let subtitle: String
        let icon: Icon
        let open: () -> Void
    }

    private static let maximumMatches = 40

    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: Match.ID?
    @FocusState private var isFocused: Bool

    var body: some View {
        let matches = matches
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Section, application ou paquet", text: $search)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onSubmit { open(matches.first { $0.id == selection } ?? matches.first) }
                    .onKeyPress(.downArrow) { move(by: 1, in: matches) }
                    .onKeyPress(.upArrow) { move(by: -1, in: matches) }
            }
            .font(.title3)
            .padding(16)
            Divider()
            if matches.isEmpty {
                EmptySearchView(search: $search)
            } else {
                ScrollViewReader { proxy in
                    List(matches, selection: $selection) { match in
                        row(for: match)
                            .contentShape(.rect)
                            .onTapGesture { open(match) }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { open(match) }
                    }
                    .scrollContentBackground(.hidden)
                    .onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
            Divider()
            HStack(spacing: 16) {
                KeyHint(keys: ["↑", "↓"], action: "Parcourir")
                KeyHint(keys: ["↩"], action: "Ouvrir")
                Spacer()
                KeyHint(keys: ["esc"], action: "Fermer")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 560, height: 420)
        .background(.canvas)
        .onAppear { isFocused = true }
        .onChange(of: search) { selection = nil }
        .onExitCommand { dismiss() }
        .onOutsideClick { dismiss() }
    }

    private func row(for match: Match) -> some View {
        HStack(spacing: 10) {
            switch match.icon {
            case let .symbol(name): Image(systemName: name).foregroundStyle(.brandSoft).frame(width: 22).accessibilityHidden(true)
            case let .application(url): AppIcon(url: url, length: 22)
            }
            Text(match.title)
            Spacer(minLength: 8)
            Text(match.subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.vertical, 3)
    }

    private var matches: [Match] {
        let visible = AppSection.allCases.filter(state.settings.isVisible)
        let sections = visible.map { section in
            Match(id: "section:\(section.rawValue)", title: String(localized: section.title), subtitle: String(localized: "Section"), icon: .symbol(section.symbol)) {
                state.section = section
            }
        }
        guard !search.isEmpty else { return sections }
        let described = visible.filter { !matches(String(localized: $0.title)) && matches(String(localized: $0.summary)) }
        let related = sections.filter { match in described.contains { match.id == "section:\($0.rawValue)" } }
        let tabs = visible.flatMap(tabs)
        let applications = state.applications.map { app in
            Match(id: app.id, title: app.identity.displayName, subtitle: String(localized: "Application"), icon: .application(app.identity.bundleURL)) {
                state.review(app, isRemoved: false)
            }
        }
        let packages = !state.settings.isVisible(.packages) ? [] : (state.inventory.formulae + state.inventory.casks).map { package in
            Match(id: package.id, title: package.name, subtitle: "Homebrew", icon: .symbol(AppSection.packages.symbol)) {
                state.showPackage(package)
            }
        }
        return Array(((sections + tabs + applications + packages).filter { matches($0.title) } + related).prefix(Self.maximumMatches))
    }

    private func matches(_ text: String) -> Bool { text.localizedStandardContains(search) }

    private func tabs(of section: AppSection) -> [Match] {
        switch section {
        case .network: NetworkTab.allCases.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        case .backups: BackupsTab.allCases.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        case .extensions: ExtensionsTab.allCases.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        case .storage: state.storageTabs.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        case .environment: EnvironmentTab.allCases.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        case .keys: KeysTab.allCases.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        case .activity: ActivityTab.allCases.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        case .help: HelpTab.allCases.map { tab in match(tab: tab.title, of: section) { state.show(tab) } }
        default: []
        }
    }

    private func match(tab: LocalizedStringResource, of section: AppSection, open: @escaping () -> Void) -> Match {
        Match(
            id: "tab:\(section.rawValue):\(tab.key)",
            title: String(localized: tab),
            subtitle: String(localized: section.title),
            icon: .symbol(section.symbol),
            open: open
        )
    }

    private func move(by offset: Int, in matches: [Match]) -> KeyPress.Result {
        guard !matches.isEmpty else { return .ignored }
        let current = matches.firstIndex { $0.id == selection } ?? (offset > 0 ? -1 : 0)
        let match = matches[min(max(current + offset, 0), matches.count - 1)]
        selection = match.id
        AccessibilityNotification.Announcement("\(match.title), \(match.subtitle)").post()
        return .handled
    }

    private func open(_ match: Match?) {
        guard let match else { return }
        match.open()
        dismiss()
    }
}

private struct KeyHint: View {
    let keys: [String]
    let action: LocalizedStringResource

    var body: some View {
        HStack(spacing: 4) {
            KeyCaps(keys: keys)
            Text(action).font(.caption)
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

private struct OutsideClickModifier: ViewModifier {
    @State private var monitor: Any?
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                    guard event.window?.attachedSheet != nil else { return event }
                    action()
                    return nil
                }
            }
            .onDisappear {
                monitor.map(NSEvent.removeMonitor)
                monitor = nil
            }
    }
}

private extension View {
    func onOutsideClick(perform action: @escaping () -> Void) -> some View {
        modifier(OutsideClickModifier(action: action))
    }
}
