import AppKit
import WebKit

/// Shows the web UI inside the app instead of handing it to a browser.
@MainActor
final class WebWindow: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    private let url: URL
    private var window: NSWindow?
    private var backgroundObservation: NSKeyValueObservation?
    private weak var page: WKWebView?
    private weak var titleLabel: NSTextField?
    private let about = AboutPanel()

    init(url: URL) {
        self.url = url
    }

    func show() {
        let shown = window ?? makeWindow()
        window = shown
        shown.makeKeyAndOrderFront(nil)
        shown.placeButtons()
        NSApp.activate()
    }

    @objc
    func showMainWindow() {
        show()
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

    @objc
    func showPrivacyPolicy() {
        DocumentWindows.shared.showPrivacyPolicy()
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
        // What makes the page feel like an app: more room below the transparent
        // title bar, no app name in the top bar (the title bar shows it), and
        // only fields and `data-selectable` values can be selected. The
        // browser version gets none of this.
        let appStyle = """
        const style = document.createElement("style")
        style.textContent = `
            main { padding-top: 2.5rem !important }
            #app-name { display: none !important }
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
        insetWindowButtons(of: created)
        titleLabel = created.showTitleAfterButtons()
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

    /// Moves the window buttons further in from the corner while the title bar
    /// keeps its height. AppKit puts them back whenever it lays the bar out, so
    /// each such move is answered.
    private func insetWindowButtons(of window: NSWindow) {
        for button in window.buttons {
            button.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowButtonMoved),
                name: NSView.frameDidChangeNotification,
                object: button
            )
        }
        for name in [
            NSWindow.didResizeNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.didEnterFullScreenNotification,
            NSWindow.didExitFullScreenNotification
        ] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowChanged),
                name: name,
                object: window
            )
        }
    }

    @objc
    private func windowChanged(_ notification: Notification) {
        guard let changed = notification.object as? NSWindow else { return }
        changed.placeButtons()
        titleLabel?.font = changed.titleFont
    }

    @objc
    private func windowButtonMoved(_ notification: Notification) {
        (notification.object as? NSView)?.window?.placeButtons()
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
    var buttons: [NSButton] {
        [.closeButton, .miniaturizeButton, .zoomButton].compactMap(standardWindowButton)
    }

    /// Larger than usual in a window; full screen keeps the system's size.
    var titleFont: NSFont {
        .titleBarFont(ofSize: styleMask.contains(.fullScreen) ? 0 : 16)
    }

    /// The first button's centre ends up 26 points from the left and the top.
    func placeButtons() {
        // In full screen the bar is the system's.
        guard !styleMask.contains(.fullScreen) else { return }

        for (index, button) in buttons.enumerated() {
            guard let titlebar = unsafe button.superview else { continue }
            let origin = NSPoint(
                x: 26 - button.frame.width / 2 + 23 * CGFloat(index),
                y: titlebar.frame.height - 26 - button.frame.height / 2
            )
            // Moving a button that is in place would notify forever.
            if button.frame.origin != origin {
                button.setFrameOrigin(origin)
            }
        }
    }

    /// AppKit lays its own title out for buttons where it put them, so the
    /// title is a label of our own that follows them.
    func showTitleAfterButtons() -> NSTextField? {
        guard let button = buttons.last, let titlebar = unsafe button.superview else { return nil }

        titleVisibility = .hidden
        let label = NSTextField(labelWithString: title)
        label.font = titleFont
        label.translatesAutoresizingMaskIntoConstraints = false
        titlebar.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: button.centerYAnchor)
        ])
        return label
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
