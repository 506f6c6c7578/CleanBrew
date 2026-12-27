import Foundation

package enum ProjectArtifact: String, CaseIterable, Sendable {
    case nodeModules = "node_modules"
    case pythonEnvironment = ".venv"
    case cargoTarget = "target"
    case swiftBuild = ".build"

    package var title: LocalizedStringResource {
        switch self {
        case .nodeModules: "Paquets JavaScript"
        case .pythonEnvironment: "Environnement Python"
        case .cargoTarget: "Compilation Rust"
        case .swiftBuild: "Compilation Swift"
        }
    }

    private var requiredFiles: [String] {
        switch self {
        case .nodeModules: ["package.json"]
        case .pythonEnvironment: [".venv/pyvenv.cfg"]
        case .cargoTarget: ["Cargo.toml", "target/CACHEDIR.TAG"]
        case .swiftBuild: ["Package.swift", ".build/workspace-state.json"]
        }
    }

    private var lockfiles: [String] {
        switch self {
        case .nodeModules:
            ["package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb"]
        case .pythonEnvironment: ["uv.lock", "poetry.lock", "pdm.lock", "Pipfile.lock"]
        case .cargoTarget: ["Cargo.lock"]
        case .swiftBuild: ["Package.resolved"]
        }
    }

    package func isRegenerable(in project: URL) -> Bool {
        func exists(_ name: String) -> Bool { FileInspector.exists(project.appending(path: name).path) }
        return requiredFiles.allSatisfy(exists) && lockfiles.contains(where: exists)
    }
}

package struct ProjectArtifactItem: Identifiable, Hashable, Sendable {
    package let artifact: ProjectArtifact
    package let file: CleanableFile
    package let lastActivity: Date?
    package let size: Int64

    package var id: String { file.url.path }
    package var projectName: String { file.url.deletingLastPathComponent().lastPathComponent }

    package func isInactive(since date: Date) -> Bool {
        lastActivity.map { $0 < date } ?? false
    }
}
