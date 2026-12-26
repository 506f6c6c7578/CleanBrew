import Foundation

package enum Confidence: Int, Comparable, CaseIterable, Sendable {
    case weak = 40
    case probable = 70
    case exact = 100

    package var percentage: String { (Double(rawValue) / 100).formatted(.percent) }

    package static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

package enum Evidence: Hashable, Sendable {
    case bundleIdentifier
    case embeddedComponent
    case applicationGroup
    case launchProgram
    case caskDeclaration(token: String)
    case applicationName
    case vendorComponent
    case undeclaredChild
    case vendorFolder
    case vendorIdentifier

    package var confidence: Confidence {
        switch self {
        case .bundleIdentifier, .embeddedComponent, .applicationGroup, .launchProgram, .caskDeclaration: .exact
        case .applicationName, .vendorComponent: .probable
        case .undeclaredChild, .vendorFolder, .vendorIdentifier: .weak
        }
    }

    package var explanation: LocalizedStringResource {
        switch self {
        case .bundleIdentifier: "Identifiant exact de l'application"
        case .embeddedComponent: "Composant embarqué dans l'application"
        case .applicationGroup: "Groupe déclaré dans la signature de l'application"
        case .launchProgram: "Lance un programme de l'application"
        case let .caskDeclaration(token): "Déclaré par le cask \(token)"
        case .applicationName: "Nom exact de l'application"
        case .vendorComponent: "Composant embarqué, commun à l'éditeur"
        case .undeclaredChild: "Sous-identifiant non déclaré par l'application"
        case .vendorFolder: "Dossier au nom de l'éditeur"
        case .vendorIdentifier: "Identifiant du même éditeur"
        }
    }
}

package struct FileFingerprint: Hashable, Sendable {
    package let device: Int32
    package let inode: UInt64
}

package struct CleanableFile: Hashable, Sendable {
    package let url: URL
    package let fingerprint: FileFingerprint
    package let scope: CleaningScope

    package init(url: URL, fingerprint: FileFingerprint, scope: CleaningScope) {
        self.url = url
        self.fingerprint = fingerprint
        self.scope = scope
    }
}

package struct ArtifactItem: Identifiable, Hashable, Sendable {
    package let file: CleanableFile
    package let locationName: String
    package let confidence: Confidence
    package let evidence: Evidence
    package let sharedWith: [String]
    package var size: Int64?

    package var id: String { file.url.path }
    package var url: URL { file.url }
    package var isLocked: Bool { !sharedWith.isEmpty }
    package var isSelectedByDefault: Bool { !isLocked && confidence >= .probable }

    package init(
        file: CleanableFile,
        locationName: String,
        confidence: Confidence,
        evidence: Evidence,
        sharedWith: [String] = [],
        size: Int64? = nil
    ) {
        self.file = file
        self.locationName = locationName
        self.confidence = confidence
        self.evidence = evidence
        self.sharedWith = sharedWith
        self.size = size
    }
}

package struct OrphanItem: Identifiable, Hashable, Sendable {
    package enum Doubt: Hashable, Sendable {
        case vendorInstalled(String)
        case recentlyModified(Date)
    }

    package let file: CleanableFile
    package let locationName: String
    package let identifier: String
    package let doubt: Doubt?
    package var size: Int64?

    package var id: String { file.url.path }
    package var confidence: Confidence { doubt == nil ? .probable : .weak }
}
