import AppKit
import UniformTypeIdentifiers

/// Runs in the app, one system question after the other. Asking for what is
/// already ours is skipped, so it asks nothing twice.
@MainActor
enum DefaultAppsRegistration {
    private static var isRunning = false

    static func run() {
        guard !isRunning, let identifier = Bundle.main.bundleIdentifier else { return }
        isRunning = true
        NSApp.activate()

        Task {
            let workspace = NSWorkspace.shared
            let app = Bundle.main.bundleURL

            if !DefaultApps.opensTorrentFiles(identifier) {
                do {
                    try await workspace.setDefaultApplication(at: app, toOpen: DefaultApps.torrentFileType)
                } catch {
                    launcherLog("Default for .torrent files not changed: \(error.localizedDescription)")
                }
            }

            if !DefaultApps.opensMagnetLinks(identifier) {
                do {
                    try await workspace.setDefaultApplication(
                        at: app,
                        toOpenURLsWithScheme: DefaultApps.magnetScheme
                    )
                } catch {
                    launcherLog("Default for magnet links not changed: \(error.localizedDescription)")
                }
            }

            isRunning = false
        }
    }
}

/// "Set as default" for the sandboxed app.
///
/// The legacy `LSSetDefault…` calls the DMG app uses set only the viewer role
/// and leave the handler macOS actually opens files with. `NSWorkspace` sets
/// the real default, and macOS asks the user to confirm each change.
enum DefaultApps {
    static let magnetScheme = "magnet"

    /// The type macOS gives a `.torrent` file on this Mac. Another client can
    /// export its own type for the extension, so the shared identifier alone
    /// is not enough.
    static var torrentFileType: UTType {
        UTType(filenameExtension: "torrent") ?? UTType(importedAs: "org.bittorrent.torrent")
    }

    static func opensTorrentFiles(_ bundleIdentifier: String) -> Bool {
        matches(NSWorkspace.shared.urlForApplication(toOpen: torrentFileType), bundleIdentifier)
    }

    static func opensMagnetLinks(_ bundleIdentifier: String) -> Bool {
        guard let url = URL(string: "\(magnetScheme):") else { return false }
        return matches(NSWorkspace.shared.urlForApplication(toOpen: url), bundleIdentifier)
    }

    private static func matches(_ application: URL?, _ bundleIdentifier: String) -> Bool {
        let handler = application.flatMap { Bundle(url: $0)?.bundleIdentifier }
        return handler?.caseInsensitiveCompare(bundleIdentifier) == .orderedSame
    }
}
