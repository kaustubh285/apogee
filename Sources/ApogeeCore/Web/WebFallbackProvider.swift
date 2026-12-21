import Foundation

/// Last resort: "Search the web for …". The view model hides it whenever anything else matched.
public struct WebFallbackProvider: SearchProvider {
    private let settings: @Sendable () -> Settings
    private let open: @MainActor @Sendable (URL) -> Void

    public init(settings: @escaping @Sendable () -> Settings, open: @escaping @MainActor @Sendable (URL) -> Void) {
        self.settings = settings
        self.open = open
    }

    static func url(for query: String, template: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#?")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed),
              template.contains("%s") else { return nil }
        // Web addresses only: a hand-edited setting must not be able to open files or launch other apps.
        guard let url = URL(string: template.replacingOccurrences(of: "%s", with: encoded)), PrivateFile.isWebURL(url) else { return nil }
        return url
    }

    public func results(for query: String) -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = Self.url(for: trimmed, template: settings().webSearchURL) else { return [] }
        let open = open
        return [SearchResult(
            id: "web:\(trimmed)",
            title: "Search the web for “\(trimmed)”",
            subtitle: "Default browser",
            icon: .symbol("arrow.up.right"),
            primary: SearchAction("Search") { open(url) },
            style: .fallback
        )]
    }
}
