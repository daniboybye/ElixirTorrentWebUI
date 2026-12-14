import AppKit
import UniformTypeIdentifiers

/// Runs in the app, which is what shows macOS's question to the user.
///
/// Only `.torrent` files: macOS refuses a sandboxed app any change of the app
/// that opens a URL scheme such as `magnet`, without saying so to the caller.
@MainActor
enum DefaultAppsRegistration {
    private static var isRunning = false

    static func run() {
        guard !isRunning, let identifier = Bundle.main.bundleIdentifier,
            !DefaultApps.opensTorrentFiles(identifier)
        else { return }
        isRunning = true
        NSApp.activate()

        Task {
            do {
                try await NSWorkspace.shared.setDefaultApplication(
                    at: Bundle.main.bundleURL,
                    toOpen: DefaultApps.torrentFileType
                )
            } catch {
                launcherLog("Default for .torrent files not changed: \(error.localizedDescription)")
            }

            isRunning = false
        }
    }
}

/// "Set as default" for the sandboxed app.
///
/// The legacy `LSSetDefault…` calls the DMG app uses set only the viewer role
/// and leave the handler macOS actually opens files with. `NSWorkspace` sets
/// the real default, and macOS asks the user to confirm the change.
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
