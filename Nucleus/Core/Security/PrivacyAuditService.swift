import Foundation
import SQLite3

package enum PrivacyPermission: String, CaseIterable, Sendable {
    case fullDiskAccess = "kTCCServiceSystemPolicyAllFiles"
    case accessibility = "kTCCServiceAccessibility"
    case screenCapture = "kTCCServiceScreenCapture"
    case inputMonitoring = "kTCCServiceListenEvent"
    case camera = "kTCCServiceCamera"
    case microphone = "kTCCServiceMicrophone"

    package var title: LocalizedStringResource {
        switch self {
        case .fullDiskAccess: "Accès complet au disque"
        case .accessibility: "Accessibilité"
        case .screenCapture: "Enregistrement de l'écran"
        case .inputMonitoring: "Surveillance du clavier"
        case .camera: "Caméra"
        case .microphone: "Micro"
        }
    }

    package var risk: LocalizedStringResource {
        switch self {
        case .fullDiskAccess: "Peut lire vos fichiers, vos messages et les données des autres applications."
        case .accessibility: "Peut contrôler votre Mac : cliquer, saisir du texte et lire les fenêtres."
        case .screenCapture: "Peut voir tout ce qui s'affiche à l'écran."
        case .inputMonitoring: "Peut lire tout ce que vous tapez, y compris hors de sa fenêtre."
        case .camera: "Peut utiliser la caméra."
        case .microphone: "Peut enregistrer le son du micro."
        }
    }

    var isStoredPerUser: Bool {
        switch self {
        case .camera, .microphone: true
        case .fullDiskAccess, .accessibility, .screenCapture, .inputMonitoring: false
        }
    }

    package var settingsURL: URL? {
        let anchor = switch self {
        case .fullDiskAccess: "AllFiles"
        case .accessibility: "Accessibility"
        case .screenCapture: "ScreenCapture"
        case .inputMonitoring: "ListenEvent"
        case .camera: "Camera"
        case .microphone: "Microphone"
        }
        return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_\(anchor)")
    }
}

package struct PrivacyGrant: Identifiable, Hashable, Sendable {
    package let permission: PrivacyPermission
    package let client: String
    package let location: URL?

    package var id: String { permission.rawValue + client }
    package var name: String { location?.deletingPathExtension().lastPathComponent ?? client }
}

package struct PrivacyLeftover: Identifiable, Hashable, Sendable {
    package let client: String
    package let permissions: [PrivacyPermission]

    package var id: String { client }
}

package struct PrivacyAudit: Hashable, Sendable {
    package static let empty = PrivacyAudit(grants: [], hiddenPermissions: [])

    package let grants: [PrivacyGrant]
    package let hiddenPermissions: Set<PrivacyPermission>

    package func installedGrants(for permission: PrivacyPermission) -> [PrivacyGrant] {
        grants.filter { $0.permission == permission && $0.location != nil }
    }

    package var leftovers: [PrivacyLeftover] {
        Dictionary(grouping: grants.filter { $0.location == nil }, by: \.client)
            .map { client, grants in
                let permissions = Set(grants.map(\.permission))
                return PrivacyLeftover(client: client, permissions: PrivacyPermission.allCases.filter(permissions.contains))
            }
            .sorted { $0.client.localizedCaseInsensitiveCompare($1.client) == .orderedAscending }
    }
}

package enum PrivacyAuditError: DescribedError, Sendable {
    case inaccessible
    case unreadable

    package var message: LocalizedStringResource {
        switch self {
        case .inaccessible: "L'accès complet au disque est nécessaire pour lire les autorisations"
        case .unreadable: "Le format des autorisations de cette version de macOS n'est pas reconnu"
        }
    }
}

package struct PrivacyAuditService: Sendable {
    private static let query = "SELECT service, client, client_type FROM access WHERE auth_value IN (2, 3)"

    private let systemDatabase: URL
    private let userDatabase: URL
    private let runtime: any ApplicationRuntime

    package init(layout: FileSystemLayout = .system, runtime: any ApplicationRuntime = SystemApplicationRuntime()) {
        let path = "Application Support/com.apple.TCC/TCC.db"
        systemDatabase = layout.sharedLibrary.appending(path: path)
        userDatabase = layout.userLibrary.appending(path: path)
        self.runtime = runtime
    }

    package func audit() async throws(PrivacyAuditError) -> PrivacyAudit {
        var grants = Set(try grants(in: systemDatabase))
        let isUserDatabaseHidden = FileInspector.isMissing(userDatabase.deletingLastPathComponent().path)
        if !isUserDatabaseHidden { grants.formUnion(try self.grants(in: userDatabase)) }
        return PrivacyAudit(
            grants: grants.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
            hiddenPermissions: isUserDatabaseHidden ? Set(PrivacyPermission.allCases.filter(\.isStoredPerUser)) : []
        )
    }

    private func grants(in database: URL) throws(PrivacyAuditError) -> [PrivacyGrant] {
        var connection: OpaquePointer?
        defer { sqlite3_close(connection) }
        guard sqlite3_open_v2(database.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw .inaccessible }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        switch sqlite3_prepare_v2(connection, Self.query, -1, &statement, nil) {
        case SQLITE_OK: break
        case SQLITE_ERROR: throw .unreadable
        default: throw .inaccessible
        }

        var grants: [PrivacyGrant] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let service = sqlite3_column_text(statement, 0), let client = sqlite3_column_text(statement, 1),
                  let permission = PrivacyPermission(rawValue: String(cString: service))
            else { continue }
            let name = String(cString: client)
            let isPath = sqlite3_column_int(statement, 2) == 1
            grants.append(PrivacyGrant(permission: permission, client: name, location: location(of: name, isPath: isPath)))
        }
        return grants
    }

    private func location(of client: String, isPath: Bool) -> URL? {
        guard isPath else { return runtime.installedLocations(ofIdentifier: client).first }
        guard FileInspector.exists(client) else { return nil }
        let components = client.split(separator: "/")
        guard let bundle = components.firstIndex(where: { $0.hasSuffix(".app") }) else { return URL(filePath: client) }
        return URL(filePath: "/" + components[...bundle].joined(separator: "/"))
    }
}
