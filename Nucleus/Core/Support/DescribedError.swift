import Foundation

package protocol DescribedError: LocalizedError {
    var message: LocalizedStringResource { get }
}

extension DescribedError {
    package var errorDescription: String? { String(localized: message) }
}
