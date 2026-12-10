import Foundation

struct SdbError: LocalizedError {
    let message: String
    let timeout: Bool

    init(_ message: String, timeout: Bool = false) {
        self.message = message
        self.timeout = timeout
    }

    var errorDescription: String? { message }
}
