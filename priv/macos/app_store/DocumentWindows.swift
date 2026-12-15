import AppKit
import WebKit

/// Windows of the app's own for what About links to: the third-party licenses
/// as scrollable text and the privacy policy as a web page. Each is made once
/// and shown again; its title follows the language at the time it is shown.
@MainActor
final class DocumentWindows: NSObject, WKNavigationDelegate {
    static let shared = DocumentWindows()

    /// Published from `site/` by the Pages workflow; the App Store listing links it too.
    static let privacyPolicy = URL(string: "https://daniboybye.github.io/ElixirTorrentWebUI/privacy/")!

    private var licenses: NSWindow?
    private var privacy: NSWindow?

    private static func isSite(_ url: URL) -> Bool {
        url.scheme == privacyPolicy.scheme
            && url.host == privacyPolicy.host
            && url.path.hasPrefix("/ElixirTorrentWebUI/")
    }

    func showLicenses() {
        let shown = licenses ?? makeLicensesWindow()
        licenses = shown
        present(shown, title: NativeText.get("licenses", "Third-Party Licenses"))
    }

    func showPrivacyPolicy() {
        let shown = privacy ?? makePrivacyWindow()
        privacy = shown
        present(shown, title: NativeText.get("privacyPolicy", "Privacy Policy"))
    }

    private func present(_ window: NSWindow, title: String) {
        window.title = title
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The build writes the file from what the release actually bundles.
    private func makeLicensesWindow() -> NSWindow {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.isSelectable = true
            text.isRichText = false
            text.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            text.textColor = .labelColor
            text.textContainerInset = NSSize(width: 12, height: 12)
            text.string = Bundle.main
                .url(forResource: "THIRD-PARTY-LICENSES", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        }

        return makeWindow(content: scroll, size: NSSize(width: 680, height: 560), name: "licenses")
    }

    private func makePrivacyWindow() -> NSWindow {
        let configuration = WKWebViewConfiguration()
        // Nothing the page sets outlives the window.
        configuration.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.load(URLRequest(url: Self.privacyPolicy))

        return makeWindow(content: webView, size: NSSize(width: 760, height: 720), name: "privacy")
    }

    private func makeWindow(content: NSView, size: NSSize, name: String) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 360, height: 300)
        window.contentView = content
        window.center()
        window.setFrameAutosaveName(name)
        return window
    }

    /// The site's own pages open here; any other link goes to the browser.
    /// The protocol declares the handler escaping.
    func webView(
        _: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        // swiftlint:disable:next unneeded_escaping
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let target = action.request.url else {
            decisionHandler(.cancel)
            return
        }
        if Self.isSite(target) || target.scheme == "about" {
            decisionHandler(.allow)
        } else {
            NSWorkspace.shared.open(target)
            decisionHandler(.cancel)
        }
    }

    // The protocol declares the parameter this way.
    // swiftlint:disable:next implicitly_unwrapped_optional
    func webView(_ webView: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError _: any Error) {
        let link = Self.privacyPolicy.absoluteString
        let message = NativeText.get(
            "privacyUnavailable",
            "The privacy policy could not be loaded. Check your internet connection."
        )
        webView.loadHTMLString(
            """
            <meta name="viewport" content="width=device-width">
            <style>:root { color-scheme: light dark }</style>
            <style>body { font: 15px -apple-system, sans-serif; margin: 2rem; line-height: 1.5 }</style>
            <p>\(message)</p>
            <p><a href="\(link)">\(link)</a></p>
            """,
            baseURL: nil
        )
    }
}
