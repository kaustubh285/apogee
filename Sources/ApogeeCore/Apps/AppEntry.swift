import Foundation

public struct AppEntry: Equatable, Sendable {
    public let name: String
    public let path: String
    public let bundleID: String?

    public init(name: String, path: String, bundleID: String? = nil) {
        self.name = name
        self.path = path
        self.bundleID = bundleID
    }

    /// Launch counts are keyed by bundle id, so they survive an app moving folders.
    public var id: String { bundleID ?? path }
}
