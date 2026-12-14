import AppKit

/// Items run the same actions as the buttons on the page.
@MainActor
enum MainMenu {
    static func install(target: WebWindow, appName: String) {
        let app = NSMenu()
        add("About \(appName)", #selector(WebWindow.showAbout), "", to: app, target: target)
        app.addItem(.separator())
        add("Settings…", #selector(WebWindow.openSettings), ",", to: app, target: target)
        app.addItem(.separator())
        add("Hide \(appName)", #selector(NSApplication.hide(_:)), "h", to: app)
        add("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q", to: app)

        let file = NSMenu(title: "File")
        add("Add Torrent…", #selector(WebWindow.addTorrent), "o", to: file, target: target)
        add("Add Magnet from Clipboard", #selector(WebWindow.addMagnet), "O", to: file, target: target)

        // Without these the standard editing shortcuts do not reach the page.
        let edit = NSMenu(title: "Edit")
        add("Cut", #selector(NSText.cut(_:)), "x", to: edit)
        add("Copy", #selector(NSText.copy(_:)), "c", to: edit)
        add("Paste", #selector(NSText.paste(_:)), "v", to: edit)
        add("Select All", #selector(NSText.selectAll(_:)), "a", to: edit)

        let window = NSMenu(title: "Window")
        add("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", to: window)
        add("Close", #selector(NSWindow.performClose(_:)), "w", to: window)

        let main = NSMenu()
        for menu in [app, file, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        let help = NSMenu(title: "Help")
        add("Report a Problem…", #selector(WebWindow.reportProblem), "", to: help, target: target)
        let helpItem = NSMenuItem()
        helpItem.submenu = help
        main.addItem(helpItem)
        NSApp.helpMenu = help

        NSApp.mainMenu = main
    }

    private static func add(
        _ title: String,
        _ action: Selector,
        _ key: String,
        to menu: NSMenu,
        target: AnyObject? = nil
    ) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = target
        // macOS adds a symbol to some items on its own, such as a gear to Settings.
        item.preferredImageVisibility = .hidden
    }
}
