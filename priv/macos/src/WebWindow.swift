import AppKit
import WebKit

/// Shows the web UI inside the app instead of handing it to a browser.
@MainActor
final class WebWindow: NSObject, WKUIDelegate, WKNavigationDelegate {
    private let url: URL
    private var window: NSWindow?
    private var backgroundObservation: NSKeyValueObservation?

    init(url: URL) {
        self.url = url
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func makeWindow() -> NSWindow {
        installMenu()

        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.load(URLRequest(url: url))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ElixirTorrent"
        // The title bar takes the page's own colour, so the window buttons
        // read as part of the content.
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        Self.centerTitle(in: window)
        window.contentView = webView
        backgroundObservation = webView.observe(\.underPageBackgroundColor, options: [.initial]) {
            [weak window] webView, _ in
            MainActor.assumeIsolated {
                if let window {
                    Self.paint(window, webView.underPageBackgroundColor)
                }
            }
        }
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("main")
        return window
    }

    /// AppKit puts the title next to the window buttons and has no option to
    /// centre it, so it is drawn by a label of our own.
    private static func centerTitle(in window: NSWindow) {
        guard let button = window.standardWindowButton(.closeButton), let titlebar = unsafe button.superview
        else { return }

        window.titleVisibility = .hidden
        let label = NSTextField(labelWithString: window.title)
        label.font = .titleBarFont(ofSize: 0)
        label.translatesAutoresizingMaskIntoConstraints = false
        titlebar.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: titlebar.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
    }

    /// Follows the page's theme, which the user can switch independently of
    /// the system appearance; the title has to stay readable on it.
    private static func paint(_ window: NSWindow, _ color: NSColor) {
        window.backgroundColor = color

        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        let brightness = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        window.appearance = NSAppearance(named: brightness < 0.5 ? .darkAqua : .aqua)
    }

    /// Without a main menu the standard editing shortcuts do not reach the page.
    private func installMenu() {
        let main = NSMenu()

        let app = NSMenu()
        app.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        for menu in [app, edit, windowMenu] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }

        NSApp.mainMenu = main
    }

    // File inputs (.torrent upload) do nothing in WKWebView without this.
    func webView(
        _: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame _: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void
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
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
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

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.load(URLRequest(url: url))
    }
}
