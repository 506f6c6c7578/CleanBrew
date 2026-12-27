import Foundation

package enum DeveloperCache: String, CaseIterable, Sendable {
    case xcodeDerivedData = "Library/Developer/Xcode/DerivedData"
    case xcodeDeviceSupport = "Library/Developer/Xcode/iOS DeviceSupport"
    case swiftPackageManager = "Library/Caches/org.swift.swiftpm"
    case cocoaPods = "Library/Caches/CocoaPods"
    case npm = ".npm/_cacache"
    case pnpm = "Library/Caches/pnpm"
    case yarn = "Library/Caches/Yarn"
    case bun = ".bun/install/cache"
    case playwright = "Library/Caches/ms-playwright"
    case pip = "Library/Caches/pip"
    case uv = ".cache/uv"
    case cargoArchives = ".cargo/registry/cache"
    case cargoSources = ".cargo/registry/src"
    case go = "Library/Caches/go-build"
    case gradle = ".gradle/caches"

    package var title: LocalizedStringResource {
        switch self {
        case .xcodeDerivedData: "Xcode, produits de compilation"
        case .xcodeDeviceSupport: "Xcode, symboles d'appareils iOS"
        case .swiftPackageManager: "Swift Package Manager"
        case .cocoaPods: "CocoaPods"
        case .npm: "npm"
        case .pnpm: "pnpm"
        case .yarn: "Yarn"
        case .bun: "Bun"
        case .playwright: "Playwright, navigateurs de test"
        case .pip: "pip"
        case .uv: "uv"
        case .cargoArchives: "Cargo, archives"
        case .cargoSources: "Cargo, sources"
        case .go: "Go"
        case .gradle: "Gradle"
        }
    }

    package var consequence: LocalizedStringResource {
        switch self {
        case .xcodeDerivedData, .go: "La prochaine compilation sera plus longue"
        case .xcodeDeviceSupport: "Recréé à la prochaine connexion de l'appareil"
        case .playwright: "À réinstaller avec playwright install"
        case .cargoSources: "Extrait à nouveau des archives"
        case .swiftPackageManager, .cocoaPods, .npm, .pnpm, .yarn, .bun, .pip, .uv, .cargoArchives, .gradle:
            "Les paquets seront téléchargés à nouveau"
        }
    }
}

package struct DeveloperCacheItem: Identifiable, Hashable, Sendable {
    package let cache: DeveloperCache
    package let file: CleanableFile
    package let size: Int64

    package var id: String { file.url.path }
}
