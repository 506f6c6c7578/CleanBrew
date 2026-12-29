import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct AIModelTests {
    private let sandbox: Sandbox
    private let safety: SafetyGuard

    init() throws {
        sandbox = try Sandbox()
        safety = SafetyGuard(layout: sandbox.layout)
    }

    private func home(_ path: String) -> URL { sandbox.layout.home.appending(path: path) }

    @Test func listsModelsOfEachLibrary() async throws {
        try sandbox.makeDirectory(home(".cache/huggingface/hub/models--acme--petit--modele"))
        try sandbox.makeDirectory(home(".cache/huggingface/hub/datasets--acme--textes"))
        try sandbox.makeDirectory(home(".lmstudio/models/acme/grand modele"))
        try sandbox.makeDirectory(home(".cache/lm-studio/models/acme/ancien"))
        let models = await AIModelInventory(safety: safety).scan()
        #expect(Set(models.map(\.name)) == ["acme/petit--modele", "acme/grand modele", "acme/ancien"])
        #expect(models.allSatisfy { $0.removalCommand == nil && $0.size > 0 })
    }

    @Test func readsOllamaModelsWithoutOfferingTheirFiles() async throws {
        let manifest = Data(#"{"config":{"size":10},"layers":[{"size":100},{"size":5}]}"#.utf8)
        let url = try sandbox.makeFile(home(".ollama/models/manifests/registry.ollama.ai/library/llama3/8b"), contents: manifest)
        try sandbox.makeFile(home(".ollama/models/manifests/registry.ollama.ai/library/abime/1b"), contents: Data("non".utf8))
        let models = await AIModelInventory(safety: safety).scan()
        #expect(models.map(\.name) == ["llama3:8b"])
        #expect(models.first?.size == 115)
        #expect(models.first?.removalCommand == "ollama rm llama3:8b")
        #expect(throws: SafetyViolation.self) { try safety.cleanableFile(at: url, scope: .aiModel) }
        #expect(throws: SafetyViolation.self) { try safety.validate(#require(models.first).file) }
    }

    @Test func neverBuildsACommandFromAnUnsafeName() async throws {
        let manifest = Data(#"{"layers":[{"size":100}]}"#.utf8)
        for name in ["x;reboot", "$(id)", "a b", "-f"] {
            try sandbox.makeFile(home(".ollama/models/manifests/registry.ollama.ai/library/\(name)/1b"), contents: manifest)
        }
        let models = await AIModelInventory(safety: safety).scan()
        #expect(models.count == 4)
        #expect(models.allSatisfy { $0.removalCommand == nil })
    }

    @Test func namesOllamaModelsLikeTheirCommand() {
        #expect(AIModelInventory.ollamaName(["registry.ollama.ai", "library", "gemma", "2b"]) == "gemma:2b")
        #expect(AIModelInventory.ollamaName(["registry.ollama.ai", "acme", "gemma", "2b"]) == "acme/gemma:2b")
        #expect(AIModelInventory.ollamaName(["hf.co", "acme", "gemma", "2b"]) == "hf.co/acme/gemma:2b")
    }

    @Test func refusesEverythingThatIsNotAModel() throws {
        let refused = [
            ".cache/huggingface/hub", ".cache/huggingface/token", ".cache/huggingface/hub/datasets--acme--textes",
            ".cache/huggingface/hub/models--acme--a/blobs", ".lmstudio/models", ".lmstudio/models/acme",
            ".lmstudio/models/acme/a/fichier", ".lmstudio/extensions/acme/a", ".ollama/models/blobs", "Documents/models--acme--a",
        ]
        for path in refused {
            let url = try sandbox.makeDirectory(home(path))
            #expect(throws: SafetyViolation.self, "\(path)") { try safety.cleanableFile(at: url, scope: .aiModel) }
        }
    }

    @Test func refusesLinksToOtherFolders() async throws {
        let target = try sandbox.makeDirectory(home("Documents/precieux"))
        let link = home(".cache/huggingface/hub/models--acme--lien")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(throws: SafetyViolation.self) { try safety.cleanableFile(at: link, scope: .aiModel) }
        #expect(await AIModelInventory(safety: safety).scan().isEmpty)
    }

    @Test func respectsExclusionsAndSimulation() async throws {
        let url = try sandbox.makeDirectory(home(".lmstudio/models/acme/petit"))
        let file = try safety.cleanableFile(at: url, scope: .aiModel)
        let journal = OperationJournal(fileURL: OperationJournal.defaultURL(layout: sandbox.layout))
        let cleaner = SafeCleanerService(trash: FolderTrash(directory: sandbox.trashDirectory), journal: journal)
        #expect(try await cleaner.clean([file], origin: "Test", safety: safety, dryRun: true).map(\.result) == [.simulated])
        #expect(FileInspector.exists(url.path))
        let rule = try #require(ExclusionRule("~/.lmstudio"))
        #expect(await AIModelInventory(safety: SafetyGuard(layout: sandbox.layout, exclusions: [rule])).scan().isEmpty)
        _ = try await cleaner.clean([file], origin: "Test", safety: safety, dryRun: false)
        #expect(!FileInspector.exists(url.path))
        #expect(await journal.entries().first?.isRestorable == true)
    }
}
