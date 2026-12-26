import Foundation

package struct DependencyNode: Identifiable, Hashable, Sendable {
    package let id: String
    package let name: String
    package let isRepeated: Bool
    package let children: [DependencyNode]?
}

package struct DependencyGraph: Sendable {
    package enum Direction: Sendable {
        case dependencies
        case dependents
    }

    package let names: [String]
    private let dependencies: [String: [String]]
    private let dependents: [String: [String]]

    package static let empty = DependencyGraph([:])

    package init(_ dependencies: [String: [String]]) {
        self.dependencies = dependencies
        dependents = dependencies.reduce(into: [String: [String]]()) { dependents, entry in
            for dependency in entry.value { dependents[dependency, default: []].append(entry.key) }
        }
        .mapValues { $0.sorted() }
        names = dependencies.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    package init(parsing output: String) {
        self.init(output.split(separator: "\n").reduce(into: [:]) { graph, line in
            guard let separator = line.firstIndex(of: ":") else { return }
            graph[String(line[..<separator])] = line[line.index(after: separator)...].split(separator: " ").map(String.init)
        })
    }

    package func related(to name: String, _ direction: Direction) -> [String] {
        (direction == .dependencies ? dependencies : dependents)[name] ?? []
    }

    package func tree(from name: String, _ direction: Direction) -> [DependencyNode] {
        var visited: Set<String> = [name]
        return nodes(under: name, path: name, direction, &visited)
    }

    private func nodes(under name: String, path: String, _ direction: Direction, _ visited: inout Set<String>) -> [DependencyNode] {
        related(to: name, direction).map { child in
            let id = path + ">" + child
            let isRepeated = !visited.insert(child).inserted
            let children = isRepeated ? [] : nodes(under: child, path: id, direction, &visited)
            return DependencyNode(
                id: id,
                name: child,
                isRepeated: isRepeated && !related(to: child, direction).isEmpty,
                children: children.isEmpty ? nil : children
            )
        }
    }
}
