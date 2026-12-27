import Foundation

package enum AIModelLibrary: String, CaseIterable, Sendable {
    case huggingFace
    case lmStudio
    case formerLMStudio
    case ollama

    package var title: String {
        switch self {
        case .huggingFace: "Hugging Face"
        case .lmStudio, .formerLMStudio: "LM Studio"
        case .ollama: "Ollama"
        }
    }

    var path: String {
        switch self {
        case .huggingFace: ".cache/huggingface/hub"
        case .lmStudio: ".lmstudio/models"
        case .formerLMStudio: ".cache/lm-studio/models"
        case .ollama: ".ollama/models"
        }
    }

    func holdsModel(at components: [String]) -> Bool {
        guard components.allSatisfy({ !$0.hasPrefix(".") }) else { return false }
        return switch self {
        case .huggingFace: components.count == 1 && components[0].hasPrefix(Self.huggingFacePrefix)
        case .lmStudio, .formerLMStudio: components.count == 2
        case .ollama: false
        }
    }

    static let huggingFacePrefix = "models--"
}

package struct AIModel: Identifiable, Hashable, Sendable {
    package let library: AIModelLibrary
    package let name: String
    package let file: CleanableFile
    package let size: Int64
    package let dateAdded: Date?

    package var id: String { file.url.path }
    package var isManagedByOllama: Bool { library == .ollama }

    package var removalCommand: String? {
        guard isManagedByOllama, !name.hasPrefix("-"), name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-:/".contains($0)) })
        else { return nil }
        return "ollama rm \(name)"
    }
}

package struct AIModelInventory: Sendable {
    private struct OllamaManifest: Decodable {
        struct Layer: Decodable {
            let size: Int64
        }

        let config: Layer?
        let layers: [Layer]
    }

    private static let ollamaRegistry = "registry.ollama.ai"
    private static let ollamaNamespace = "library"
    private static let ollamaDepth = 4

    private let safety: SafetyGuard

    package init(safety: SafetyGuard) {
        self.safety = safety
    }

    package func scan(progress: WorkProgress? = nil) async -> [AIModel] {
        let folders = AIModelLibrary.allCases.flatMap { library in candidates(in: library).map { (library, $0) } }
        let models = await folders.concurrentCompactMap(progress: progress) { library, url in
            guard let file = try? safety.cleanableFile(at: url, scope: .aiModel), let size = FileInspector.size(of: url), size > 0 else { return AIModel?.none }
            return AIModel(library: library, name: Self.name(of: url, in: library), file: file, size: size, dateAdded: Self.creationDate(of: url))
        }
        return (models + ollamaModels()).sorted { $0.size > $1.size }
    }

    private func candidates(in library: AIModelLibrary) -> [URL] {
        let folder = safety.layout.url(of: library)
        return switch library {
        case .huggingFace: FileInspector.children(of: folder).filter { library.holdsModel(at: [$0.lastPathComponent]) }
        case .lmStudio, .formerLMStudio: FileInspector.children(of: folder).flatMap(FileInspector.children)
        case .ollama: []
        }
    }

    private func ollamaModels() -> [AIModel] {
        let manifests = safety.layout.url(of: .ollama).appending(path: "manifests")
        return descendants(of: manifests, depth: Self.ollamaDepth).compactMap { url in
            guard let fingerprint = FileInspector.fingerprint(of: url.path), let data = try? Data(contentsOf: url),
                  let manifest = try? JSONDecoder().decode(OllamaManifest.self, from: data)
            else { return nil }
            return AIModel(
                library: .ollama,
                name: Self.ollamaName(Array(url.pathComponents.suffix(Self.ollamaDepth))),
                file: CleanableFile(url: url, fingerprint: fingerprint, scope: .aiModel),
                size: manifest.layers.reduce(manifest.config?.size ?? 0) { $0 + $1.size },
                dateAdded: Self.creationDate(of: url)
            )
        }
    }

    private func descendants(of folder: URL, depth: Int) -> [URL] {
        let children = FileInspector.children(of: folder).filter { !$0.lastPathComponent.hasPrefix(".") }
        return depth == 1 ? children : children.flatMap { descendants(of: $0, depth: depth - 1) }
    }

    static func ollamaName(_ components: [String]) -> String {
        guard components.count == ollamaDepth else { return components.joined(separator: "/") }
        let registry = components[0] == ollamaRegistry ? [] : [components[0]]
        let namespace = registry.isEmpty && components[1] == ollamaNamespace ? [] : [components[1]]
        return (registry + namespace + [components[2]]).joined(separator: "/") + ":" + components[3]
    }

    private static func name(of url: URL, in library: AIModelLibrary) -> String {
        guard library == .huggingFace else { return url.pathComponents.suffix(2).joined(separator: "/") }
        return String(url.lastPathComponent.dropFirst(AIModelLibrary.huggingFacePrefix.count)).replacing("--", with: "/", maxReplacements: 1)
    }

    private static func creationDate(of url: URL) -> Date? { FileInspector.fileStatus(of: url.path)?.creation }
}
