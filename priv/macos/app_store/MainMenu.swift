import AppKit

/// Items run the same actions as the buttons on the page.
@MainActor
enum MainMenu {
    static func install(target: WebWindow, appName: String) {
        let text = NativeText.get

        let app = NSMenu()
        add(text("about", "About \(appName)"), #selector(WebWindow.showAbout), "", to: app, target: target)
        app.addItem(.separator())
        add(text("settings", "Settings…"), #selector(WebWindow.openSettings), ",", to: app, target: target)
        app.addItem(.separator())
        add(text("hide", "Hide \(appName)"), #selector(NSApplication.hide(_:)), "h", to: app)
        add(text("quit", "Quit \(appName)"), #selector(NSApplication.terminate(_:)), "q", to: app)

        let file = NSMenu(title: text("file", "File"))
        add(text("addTorrent", "Add Torrent…"), #selector(WebWindow.addTorrent), "o", to: file, target: target)
        let magnet = text("addMagnet", "Add Magnet from Clipboard")
        add(magnet, #selector(WebWindow.addMagnet), "O", to: file, target: target)

        // Without these the standard editing shortcuts do not reach the page.
        let edit = NSMenu(title: text("edit", "Edit"))
        add(text("cut", "Cut"), #selector(NSText.cut(_:)), "x", to: edit)
        add(text("copy", "Copy"), #selector(NSText.copy(_:)), "c", to: edit)
        add(text("paste", "Paste"), #selector(NSText.paste(_:)), "v", to: edit)
        add(text("selectAll", "Select All"), #selector(NSText.selectAll(_:)), "a", to: edit)

        let window = NSMenu(title: text("window", "Window"))
        add(text("minimize", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m", to: window)
        add(text("close", "Close"), #selector(NSWindow.performClose(_:)), "w", to: window)
        window.addItem(.separator())
        // Brings the main window back once it has been closed; macOS lists
        // only open windows below.
        add(appName, #selector(WebWindow.showMainWindow), "0", to: window, target: target)

        let help = NSMenu(title: text("help", "Help"))
        let report = text("report", "Report a Problem…")
        add(report, #selector(WebWindow.reportProblem), "", to: help, target: target)
        let privacy = text("privacyPolicy", "Privacy Policy")
        add(privacy, #selector(WebWindow.showPrivacyPolicy), "", to: help, target: target)

        let main = NSMenu()
        for menu in [app, file, edit, window, help] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.helpMenu = help
        NSApp.windowsMenu = window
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
        if #available(macOS 27.0, *) {
            item.preferredImageVisibility = .hidden
        }
    }
}
