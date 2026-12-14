import AppKit
import WebKit

/// Shows the web UI inside the app instead of handing it to a browser.
@MainActor
final class WebWindow: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply,
    NSWindowDelegate {
    private let url: URL
    private var window: NSWindow?
    private var backgroundObservation: NSKeyValueObservation?
    private weak var page: WKWebView?
    private let about = AboutPanel()

    init(url: URL) {
        self.url = url
    }

    func show() {
        let shown = window ?? makeWindow()
        window = shown
        shown.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc
    func showAbout() {
        about.show()
    }

    @objc
    func openSettings() {
        click("#open-settings")
    }

    @objc
    func addTorrent() {
        click("#add-torrent-form input[type=file]")
    }

    @objc
    func addMagnet() {
        click("#paste-magnet-go")
    }

    @objc
    func reportProblem() {
        click("#open-report")
    }

    /// `evaluateJavaScript` counts as a user gesture, so this also opens the
    /// file dialog behind a file input.
    private func click(_ selector: String) {
        show()
        page?.evaluateJavaScript("document.querySelector('\(selector)')?.click()")
    }

    private func configureScripts(_ controller: WKUserContentController) {
        // "Paste magnet & Go" reads the clipboard. WebKit would put its own
        // "Paste" confirmation in front of that, so the app reads it instead.
        let clipboard = """
        navigator.clipboard.readText = () => window.webkit.messageHandlers.clipboard.postMessage(null)
        """
        // What makes the page feel like an app: its top spacing suits the tall
        // title bar, and only fields and `data-selectable` values can be
        // selected. The browser version gets none of this.
        let appStyle = """
        const style = document.createElement("style")
        style.textContent = `
            main { padding-top: 1rem !important }
            html, body { overscroll-behavior: none }
            body { -webkit-user-select: none; user-select: none }
            input, textarea, [contenteditable], [data-selectable], [data-selectable] * {
                -webkit-user-select: text; user-select: text
            }
            a, img { -webkit-user-drag: none }
        `
        document.head.appendChild(style)
        // WebKit's menu (Reload, Back…) is only useful where there is text.
        document.addEventListener("contextmenu", event => {
            if (!event.target.closest("input, textarea, [contenteditable], [data-selectable]")) {
                event.preventDefault()
            }
        })
        """
        controller.addScriptMessageHandler(self, contentWorld: .page, name: "clipboard")
        controller.addUserScript(
            WKUserScript(source: clipboard, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        controller.addUserScript(
            WKUserScript(source: appStyle, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
    }

    func userContentController(
        _: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @MainActor @Sendable (Any?, String?) -> Void
    ) {
        // Only our own page may read the clipboard.
        guard message.frameInfo.securityOrigin.host == url.host else {
            replyHandler(nil, "not allowed")
            return
        }
        replyHandler(NSPasteboard.general.string(forType: .string) ?? "", nil)
    }

    private func makeWindow() -> NSWindow {
        MainMenu.install(target: self, appName: "ElixirTorrent")

        let configuration = WKWebViewConfiguration()
        configureScripts(configuration.userContentController)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        page = webView
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.load(URLRequest(url: url))

        let created = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        created.title = "ElixirTorrent"
        // Narrower than this the page's rows no longer fit.
        created.contentMinSize = NSSize(width: 400, height: 300)
        // The title bar takes the page's own colour, so the window buttons
        // read as part of the content.
        created.titlebarAppearsTransparent = true
        created.titlebarSeparatorStyle = .none
        // An empty toolbar is what makes macOS draw the taller title bar, with
        // the window buttons further in from the corner.
        let toolbar = NSToolbar()
        toolbar.allowsDisplayModeCustomization = false
        created.toolbar = toolbar
        created.toolbarStyle = .unified
        created.delegate = self
        created.centerTitle()
        created.contentView = webView
        let background = \WKWebView.underPageBackgroundColor
        backgroundObservation = webView.observe(background, options: .initial) { [weak created] page, _ in
            MainActor.assumeIsolated { created?.paint(page.underPageBackgroundColor) }
        }
        created.isReleasedWhenClosed = false
        created.center()
        created.setFrameAutosaveName("main")
        return created
    }

    // In full screen the empty toolbar would stay as a blank strip.
    func window(
        _: NSWindow,
        willUseFullScreenPresentationOptions proposed: NSApplication.PresentationOptions
    ) -> NSApplication.PresentationOptions {
        proposed.union(.autoHideToolbar)
    }

    // File inputs (.torrent upload) do nothing in WKWebView without this.
    func webView(
        _: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame _: WKFrameInfo,
        completionHandler: @MainActor @Sendable ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        completionHandler(panel.runModal() == .OK ? panel.urls : nil)
    }

    // `data-confirm` in LiveView relies on window.confirm.
    func webView(
        _: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame _: WKFrameInfo,
        completionHandler: @MainActor @Sendable (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: NativeText.get("ok", "OK"))
        // Esc only finds an English "Cancel" on its own.
        alert.addButton(withTitle: NativeText.get("cancel", "Cancel")).keyEquivalent = "\u{1b}"
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }

    // External `target="_blank"` links belong in the user's browser.
    func webView(
        _: WKWebView,
        createWebViewWith _: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures _: WKWindowFeatures
    ) -> WKWebView? {
        if let target = navigationAction.request.url {
            NSWorkspace.shared.open(target)
        }
        return nil
    }

    // The protocol declares the parameter this way.
    // swiftlint:disable:next implicitly_unwrapped_optional
    func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
        webView.evaluateJavaScript(NativeText.script) { [weak self] result, _ in
            guard let self, let json = result as? String, NativeText.load(json) else { return }
            about.reset()
            MainMenu.install(target: self, appName: "ElixirTorrent")
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.load(URLRequest(url: url))
    }
}

private extension NSWindow {
    /// AppKit puts the title next to the window buttons and has no option to
    /// centre it, so it is drawn by a label of our own.
    func centerTitle() {
        guard let button = standardWindowButton(.closeButton), let titlebar = unsafe button.superview
        else { return }

        titleVisibility = .hidden
        let label = NSTextField(labelWithString: title)
        label.font = .titleBarFont(ofSize: 0)
        label.translatesAutoresizingMaskIntoConstraints = false
        titlebar.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: titlebar.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: button.centerYAnchor)
        ])
    }

    /// Follows the page's theme, which the user can switch independently of
    /// the system appearance; the title has to stay readable on it.
    func paint(_ color: NSColor) {
        backgroundColor = color

        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        let brightness = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        appearance = NSAppearance(named: brightness < 0.5 ? .darkAqua : .aqua)
    }
}
