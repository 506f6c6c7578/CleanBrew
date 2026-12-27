import Foundation

package enum ProcessorArchitecture: Hashable, Sendable {
    case appleSilicon
    case intel64
    case intel32
}

package enum ArchitectureReader {
    private static let headerLength = 4096
    private static let maximumSliceCount = 20
    private static let universalMagic: UInt32 = 0xCAFE_BABE
    private static let universal64Magic: UInt32 = 0xCAFE_BABF
    private static let thinMagics: Set<UInt32> = [0xFEED_FACE, 0xFEED_FACF]

    package static func architectures(of url: URL) -> Set<ProcessorArchitecture> {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        return architectures(in: (try? handle.read(upToCount: headerLength)) ?? Data())
    }

    static func architectures(in header: Data) -> Set<ProcessorArchitecture> {
        let bytes = [UInt8](header)
        guard let magic = integer(at: 0, in: bytes), let second = integer(at: 4, in: bytes) else { return [] }
        if thinMagics.contains(magic.byteSwapped) { return Set([architecture(of: second.byteSwapped)].compactMap { $0 }) }
        guard [universalMagic, universal64Magic].contains(magic), second <= maximumSliceCount else { return [] }
        let sliceLength = magic == universalMagic ? 20 : 32
        return Set((0 ..< Int(second)).compactMap { integer(at: 8 + $0 * sliceLength, in: bytes).flatMap(architecture) })
    }

    private static func integer(at offset: Int, in bytes: [UInt8]) -> UInt32? {
        guard bytes.count >= offset + 4 else { return nil }
        return bytes[offset ..< offset + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func architecture(of processor: UInt32) -> ProcessorArchitecture? {
        switch processor {
        case 0x0100_000C: .appleSilicon
        case 0x0100_0007: .intel64
        case 0x0000_0007: .intel32
        default: nil
        }
    }
}

package struct SoftwareArchitecture: Identifiable, Hashable, Sendable {
    package enum Kind: String, CaseIterable, Sendable {
        case application
        case plugin
        case command
        case helper
    }

    package enum Support: Int, CaseIterable, Sendable {
        case obsolete
        case intel
        case universal
        case native

        init?(_ architectures: Set<ProcessorArchitecture>) {
            if architectures.contains(.appleSilicon) {
                self = architectures.count > 1 ? .universal : .native
            } else if architectures.contains(.intel64) {
                self = .intel
            } else if architectures.contains(.intel32) {
                self = .obsolete
            } else {
                return nil
            }
        }

        package var needsUpdate: Bool { self == .obsolete || self == .intel }
    }

    package let url: URL
    package let name: String
    package let kind: Kind
    package let support: Support

    package var id: String { url.path }
}

package struct ArchitectureInventory: Sendable {
    private struct Candidate: Sendable {
        let url: URL
        let name: String
        let kind: SoftwareArchitecture.Kind
        let executable: URL
    }

    private static let sharedCommandFolders = ["usr/local/bin", "usr/local/sbin", "opt/homebrew/bin", "opt/homebrew/sbin"]
    private static let personalCommandFolders = [".local/bin", "bin", "go/bin", ".cargo/bin", ".bun/bin", ".deno/bin"]
    private static let rosettaComponents = [
        "Library/Apple/usr/share/rosetta/rosetta", "Library/Apple/usr/libexec/oah/libRosettaRuntime",
    ]

    private let layout: FileSystemLayout

    package init(layout: FileSystemLayout = .system) {
        self.layout = layout
    }

    package var isRosettaInstalled: Bool {
        Self.rosettaComponents.contains { FileInspector.exists(layout.root.appending(path: $0).path) }
    }

    package func scan(applications: [InstalledApp], progress: WorkProgress? = nil) async -> [SoftwareArchitecture] {
        let candidates = applications.compactMap { bundle(at: $0.identity.bundleURL, kind: .application) } + plugins() + helpers() + commands()
        return await candidates.concurrentCompactMap(progress: progress) { candidate in
            SoftwareArchitecture.Support(ArchitectureReader.architectures(of: candidate.executable)).map {
                SoftwareArchitecture(url: candidate.url, name: candidate.name, kind: candidate.kind, support: $0)
            }
        }
        .sorted { first, second in
            guard first.support == second.support else { return first.support.rawValue < second.support.rawValue }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
    }

    private func plugins() -> [Candidate] {
        AppDiscoveryService.componentURLs(in: layout).compactMap { url in
            guard let identifier = BundleReader.bundleIdentifier(at: url), !LibraryEntryName(identifier).isApple else { return nil }
            return bundle(at: url, kind: .plugin)
        }
    }

    private func bundle(at url: URL, kind: SoftwareArchitecture.Kind) -> Candidate? {
        BundleReader.executable(at: url).map {
            Candidate(url: url, name: url.deletingPathExtension().lastPathComponent, kind: kind, executable: $0)
        }
    }

    private func helpers() -> [Candidate] {
        FileInspector.children(of: layout.directory(for: .privilegedHelpers, isShared: true).url)
            .filter { FileInspector.kind(of: $0.path) == .regularFile }
            .map { Candidate(url: $0, name: $0.lastPathComponent, kind: .helper, executable: $0) }
    }

    private func commands() -> [Candidate] {
        let folders = Self.sharedCommandFolders.map { layout.root.appending(path: $0) }
            + Self.personalCommandFolders.map { layout.home.appending(path: $0) }
        var known: Set<String> = []
        return folders.flatMap(FileInspector.children).compactMap { url in
            guard let target = FileInspector.canonicalPath(url.path), !target.contains(".app/"),
                  FileInspector.kind(of: target) == .regularFile, known.insert(target).inserted
            else { return nil }
            return Candidate(url: url, name: url.lastPathComponent, kind: .command, executable: URL(filePath: target))
        }
    }
}
