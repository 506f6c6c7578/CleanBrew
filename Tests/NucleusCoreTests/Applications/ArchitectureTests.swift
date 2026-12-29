import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct ArchitectureTests {
    private static let arm64: UInt32 = 0x0100_000C
    private static let x86: UInt32 = 0x0100_0007
    private static let i386: UInt32 = 0x0000_0007

    private static func bytes(_ values: [UInt32]) -> Data {
        Data(values.flatMap { value in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) } })
    }

    private static func thin(_ processor: UInt32, magic: UInt32 = 0xFEED_FACF) -> Data {
        bytes([magic.byteSwapped, processor.byteSwapped, 0, 0])
    }

    private static func universal(_ processors: [UInt32]) -> Data {
        bytes([0xCAFE_BABE, UInt32(processors.count)] + processors.flatMap { [$0, 0, 0, 0, 0] })
    }

    @Test func readsThinAndUniversalPrograms() {
        #expect(ArchitectureReader.architectures(in: Self.thin(Self.arm64)) == [.appleSilicon])
        #expect(ArchitectureReader.architectures(in: Self.thin(Self.x86)) == [.intel64])
        #expect(ArchitectureReader.architectures(in: Self.thin(Self.i386, magic: 0xFEED_FACE)) == [.intel32])
        #expect(ArchitectureReader.architectures(in: Self.universal([Self.x86, Self.arm64])) == [.intel64, .appleSilicon])
    }

    @Test func ignoresWhatIsNotAProgram() {
        let javaClass = Self.bytes([0xCAFE_BABE, 0x0000_0041, 0x0100_0007])
        let truncated = Self.universal([Self.x86, Self.arm64]).prefix(12)
        #expect(ArchitectureReader.architectures(in: javaClass).isEmpty)
        #expect(ArchitectureReader.architectures(in: Data("#!/bin/sh\necho".utf8)).isEmpty)
        #expect(ArchitectureReader.architectures(in: Data()).isEmpty)
        #expect(ArchitectureReader.architectures(in: truncated) == [.intel64])
    }

    @Test func matchesASystemProgram() {
        #expect(ArchitectureReader.architectures(of: URL(filePath: "/bin/ls")).contains(.appleSilicon))
    }

    @Test func listsApplicationsPluginsHelpersAndCommands() async throws {
        let sandbox = try Sandbox()
        let identity = try sandbox.makeApp("Ancienne", identifier: "com.editeur.ancienne", extra: ["CFBundleExecutable": "Ancienne"])
        try sandbox.makeFile(identity.bundleURL.appending(path: "Contents/MacOS/Ancienne"), contents: Self.thin(Self.x86))
        let plugin = sandbox.sharedLibrary("Audio/Plug-Ins/VST3/Synthé.vst3")
        try sandbox.makePropertyList(plugin.appending(path: "Contents/Info.plist"), ["CFBundleIdentifier": "com.audio.synthe", "CFBundleExecutable": "Synthé"])
        try sandbox.makeFile(plugin.appending(path: "Contents/MacOS/Synthé"), contents: Self.universal([Self.x86, Self.arm64]))
        try sandbox.makeFile(sandbox.sharedLibrary("PrivilegedHelperTools/com.editeur.aide"), contents: Self.thin(Self.arm64))
        let command = try sandbox.makeFile(sandbox.layout.root.appending(path: "usr/local/Cellar/outil/bin/outil"), contents: Self.thin(Self.x86))
        let folder = sandbox.layout.root.appending(path: "usr/local/bin")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["outil", "outil-alias"] {
            try FileManager.default.createSymbolicLink(at: folder.appending(path: name), withDestinationURL: command)
        }
        try sandbox.makeFile(folder.appending(path: "script"), contents: Data("#!/bin/sh\n".utf8))

        let app = InstalledApp(identity: identity, version: nil, isFromAppStore: false, lastUsed: nil)
        let software = await ArchitectureInventory(layout: sandbox.layout).scan(applications: [app])
        #expect(software.map(\.kind).sorted { $0.rawValue < $1.rawValue } == [.application, .command, .helper, .plugin])
        #expect(software.filter(\.support.needsUpdate).map(\.kind).contains(.application))
        #expect(software.first { $0.kind == .plugin }?.support == .universal)
        #expect(software.first { $0.kind == .helper }?.support == .native)
    }

    @Test func detectsRosetta() throws {
        let sandbox = try Sandbox()
        #expect(!ArchitectureInventory(layout: sandbox.layout).isRosettaInstalled)
        try sandbox.makeFile(sandbox.layout.root.appending(path: "Library/Apple/usr/libexec/oah/libRosettaRuntime"))
        #expect(ArchitectureInventory(layout: sandbox.layout).isRosettaInstalled)
    }

    @Test func findsTheEnclosingApplication() {
        let nested = URL(filePath: "/Applications/Mon App.app/Contents/Library/Aide.app/Contents/MacOS/Aide")
        #expect(FileInspector.enclosingApplication(of: nested)?.path == "/Applications/Mon App.app")
        #expect(FileInspector.enclosingApplication(of: URL(filePath: "/usr/local/bin/outil")) == nil)
    }
}
