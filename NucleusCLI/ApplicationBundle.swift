import Foundation
import NucleusCore

enum ApplicationBundle {
    static func enter() {
        guard Bundle.main.bundleIdentifier == nil,
              let path = Bundle.main.executablePath,
              let target = FileInspector.canonicalPath(path), target != path
        else { return }
        var arguments = CommandLine.arguments.map { strdup($0) } + [nil]
        execv(target, &arguments)
        arguments.forEach { free($0) }
    }
}
