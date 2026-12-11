import Foundation

// Stub only the native endpoint binding (UUID / mount fingerprints).
// The production audit code and rsync control parser are compiled unchanged.
struct Endpoint {
    let path: String
    var available = true
    func valid() -> Bool { available }
}
struct Settings { var source: Endpoint; var target: Endpoint }
