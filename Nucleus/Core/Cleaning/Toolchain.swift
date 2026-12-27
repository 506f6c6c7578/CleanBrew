import Foundation

package enum Toolchain: String, CaseIterable, Sendable {
    case node
    case python

    package var title: String {
        switch self {
        case .node: "Node.js"
        case .python: "Python"
        }
    }

    package var manager: String {
        switch self {
        case .node: "nvm"
        case .python: "pyenv"
        }
    }

    var versionsPath: String {
        switch self {
        case .node: ".nvm/versions/node"
        case .python: ".pyenv/versions"
        }
    }

    static func isVersion(_ name: String) -> Bool {
        name.wholeMatch(of: #/v?\d+(\.\d+){1,3}[A-Za-z0-9.\-]*/#) != nil
    }
}

package struct ToolchainVersion: Identifiable, Hashable, Sendable {
    package enum Lock: Hashable, Sendable {
        case defaultVersion
        case holdsEnvironments
        case inUse
    }

    package let toolchain: Toolchain
    package let file: CleanableFile
    package let size: Int64
    package let lock: Lock?

    package var id: String { file.url.path }
    package var name: String { file.url.lastPathComponent }
}
