import Foundation

package enum ArchiveError: DescribedError, Hashable, Sendable {
    case missingTool
    case unsupported
    case damaged
    case missingVolume
    case passwordRequired
    case wrongPassword
    case invalidPassword
    case invalidZIPPassword
    case unreadable(String)
    case notWritable
    case insufficientSpace(needed: Int64)
    case nothingSelected
    case duplicateName(String)
    case invalidName
    case notCreated
    case notVerified
    case notQuarantined

    package var message: LocalizedStringResource {
        switch self {
        case .missingTool: "L'outil d'archives de Nucleus est introuvable. Réinstallez l'application."
        case .unsupported: "Ce fichier n'est pas une archive reconnue, ou son début est abîmé"
        case .damaged: "L'archive est incomplète ou abîmée"
        case .missingVolume: "Il manque une partie de cette archive découpée. Placez toutes les parties dans le même dossier."
        case .passwordRequired: "Cette archive demande un mot de passe"
        case .wrongPassword: "Le mot de passe est incorrect"
        case .invalidPassword: "Le mot de passe doit tenir sur une ligne et ne peut pas être vide"
        case .invalidZIPPassword: "Dans un ZIP, le mot de passe ne peut contenir que des lettres sans accent, des chiffres et des symboles courants, 99 au plus"
        case let .unreadable(name): "\(name) ne peut pas être lu"
        case .notWritable: "Nucleus ne peut pas écrire dans ce dossier"
        case let .insufficientSpace(needed): "Il n'y a pas assez de place sur ce disque : il faut environ \(needed.formatted(.byteCount(style: .file)))"
        case .nothingSelected: "Aucun élément à traiter"
        case let .duplicateName(name): "Plusieurs éléments s'appellent \(name) : ils ne peuvent pas être au même endroit dans l'archive"
        case .invalidName: "Ce nom d'archive ne peut pas être utilisé"
        case .notCreated: "L'archive n'a pas pu être créée"
        case .notVerified: "L'archive créée n'a pas passé la vérification : elle n'a pas été gardée"
        case .notQuarantined: "La marque de quarantaine n'a pas pu être recopiée : rien n'a été extrait"
        }
    }
}
