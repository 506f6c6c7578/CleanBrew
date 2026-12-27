import Foundation

package struct ToolchainInventory: Sendable {
    private static let maximumAliasDepth = 5

    private let safety: SafetyGuard
    private let runningExecutables: @Sendable () -> [String]

    package init(safety: SafetyGuard) {
        self.init(safety: safety, runningExecutables: SystemProcessControl.runningExecutables)
    }

    init(safety: SafetyGuard, runningExecutables: @escaping @Sendable () -> [String]) {
        self.safety = safety
        self.runningExecutables = runningExecutables
    }

    package func scan(progress: WorkProgress? = nil) async -> [ToolchainVersion] {
        let running = runningExecutables()
        return await Toolchain.allCases.flatMap { toolchain in
            let versions = FileInspector.children(of: safety.layout.url(of: toolchain)).filter { Toolchain.isVersion($0.lastPathComponent) }
            let defaults = defaultVersions(of: toolchain, among: versions.map(\.lastPathComponent))
            return versions.map { (toolchain, $0, defaults.contains($0.lastPathComponent)) }
        }
        .concurrentCompactMap(progress: progress) { toolchain, url, isDefault in
            guard let file = try? safety.cleanableFile(at: url, scope: .toolchain), let size = FileInspector.size(of: url) else { return nil }
            return ToolchainVersion(toolchain: toolchain, file: file, size: size, lock: lock(of: url, isDefault: isDefault, running: running))
        }
        .sorted { ($0.toolchain.rawValue, $1.size) < ($1.toolchain.rawValue, $0.size) }
    }

    private func lock(of url: URL, isDefault: Bool, running: [String]) -> ToolchainVersion.Lock? {
        if isDefault { return .defaultVersion }
        if running.contains(where: { FileInspector.isPath($0, inside: url.path) }) { return .inUse }
        return FileInspector.children(of: url.appending(path: "envs")).isEmpty ? nil : .holdsEnvironments
    }

    private func defaultVersions(of toolchain: Toolchain, among versions: [String]) -> Set<String> {
        let requested = switch toolchain {
        case .node: [Self.number(nodeAlias("default"))]
        case .python: words(in: safety.layout.home.appending(path: ".pyenv/version")).map(Self.number)
        }
        let matches = versions.filter { version in
            requested.contains { !$0.isEmpty && (Self.number(version) == $0 || Self.number(version).hasPrefix($0 + ".")) }
        }
        let newest = versions.max { $0.compare($1, options: .numeric) == .orderedAscending }
        return Set(matches.isEmpty ? [newest].compactMap { $0 } : matches)
    }

    private func nodeAlias(_ name: String) -> String {
        let aliases = safety.layout.home.appending(path: ".nvm/alias")
        var target = name
        for _ in 0 ..< Self.maximumAliasDepth {
            guard !target.split(separator: "/").contains(".."), let next = words(in: aliases.appending(path: target)).first else { break }
            target = next
        }
        return target
    }

    private func words(in file: URL) -> [String] {
        ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func number(_ version: some StringProtocol) -> String {
        String(version.hasPrefix("v") ? version.dropFirst() : version[...])
    }
}
