import Foundation
import Testing
@testable import ApogeeCore

@Suite struct WebFallbackTests {
    private let provider = WebFallbackProvider(settings: { Settings() }, open: { _ in })

    @Test func buildsEncodedURL() {
        let url = WebFallbackProvider.url(for: "c++ & swift?", template: "https://example.com/?q=%s")
        #expect(url?.absoluteString == "https://example.com/?q=c%2B%2B%20%26%20swift%3F")
    }

    @Test func rejectsTemplateWithoutPlaceholder() {
        #expect(WebFallbackProvider.url(for: "x", template: "https://example.com") == nil)
    }

    @Test func offersOneFallbackRow() {
        let r = provider.results(for: "zzq")
        #expect(r.count == 1)
        #expect(r[0].style == .fallback)
        #expect(r[0].title == "Search the web for “zzq”")
        #expect(provider.results(for: "  ").isEmpty)
    }
}
