import AppKit
import Darwin
import Foundation

/// Behaviour that only applies inside the App Sandbox (Mac App Store build).
/// The regular DMG build never takes these paths.
enum Sandbox {
    static let isActive = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    static let requestName = "folder-request"
    static let responseName = "folder-response"
    private static let bookmarksKey = "downloadFolderBookmarks"

    /// A sandboxed child may only be signed with `inherit`, so the release
    /// cannot re-run the main executable. The bundle ships a second copy.
    static var helperPath: String? {
        Bundle.main.executableURL?
            .deletingLastPathComponent()
            .appendingPathComponent("ElixirTorrentHelper").path
    }

    static var dataDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("ElixirTorrentWebUI", isDirectory: true)
    }

    /// Re-opens access to every folder the user picked in earlier launches.
    /// The engine stores plain paths, so access is held until the app exits.
    static func restoreFolderAccess() {
        let stored = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
        var kept: [Data] = []

        for data in stored {
            var stale = false
            do {
                let url = try URL(
                    resolvingBookmarkData: data,
                    options: .withSecurityScope,
                    bookmarkDataIsStale: &stale
                )
                let granted = url.startAccessingSecurityScopedResource()
                launcherLog("Folder access restored granted=\(granted) stale=\(stale)")
                kept.append(stale ? (try? url.bookmarkData(options: .withSecurityScope)) ?? data : data)
            } catch {
                launcherLog("Could not restore folder access: \(error)")
                // Keep it: the volume may only be unmounted right now.
                kept.append(data)
            }
        }

        UserDefaults.standard.set(kept, forKey: bookmarksKey)
    }

    static func remember(folder: URL) {
        do {
            let data = try folder.bookmarkData(options: .withSecurityScope)
            var stored = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
            stored.append(data)
            UserDefaults.standard.set(stored, forKey: bookmarksKey)
        } catch {
            launcherLog("Could not save folder bookmark: \(error)")
        }
    }

    /// `--pick-folder`: the panel must be shown by the app itself, so ask it
    /// through the data directory and print what the user chose.
    static func requestFolderFromApp(timeoutSeconds: TimeInterval) -> String? {
        let response = dataDirectory.appendingPathComponent(responseName)
        try? FileManager.default.removeItem(at: response)

        let request = dataDirectory.appendingPathComponent(requestName)
        guard FileManager.default.createFile(atPath: request.path, contents: nil) else { return nil }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if let path = try? String(contentsOf: response, encoding: .utf8) {
                try? FileManager.default.removeItem(at: response)
                return path
            }
            usleep(100_000)
        }
        return nil
    }

    static func isListening(port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(port).bigEndian)
        address.sin_addr.s_addr = unsafe inet_addr("127.0.0.1")

        let connected = withUnsafeBytes(of: &address) { bytes in
            unsafe connect(
                descriptor,
                bytes.baseAddress!.assumingMemoryBound(to: sockaddr.self),
                socklen_t(bytes.count)
            )
        }
        return connected == 0
    }
}

/// Watches the data directory for `--pick-folder` requests from the release.
@MainActor
final class FolderRequestWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var isPicking = false

    func start() {
        let directory = Sandbox.dataDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(Sandbox.requestName))

        let descriptor = unsafe open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else {
            launcherLog("Could not watch \(directory.path) for folder requests")
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: .write,
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.handleRequest() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    private func handleRequest() {
        let directory = Sandbox.dataDirectory
        let request = directory.appendingPathComponent(Sandbox.requestName)
        guard (try? FileManager.default.removeItem(at: request)) != nil else { return }

        isPicking = true
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true

        // Not `runModal`: that would also hold up quitting the app.
        panel.begin { response in
            var chosen = ""
            self.isPicking = false
            if response == .OK, let url = panel.url {
                Sandbox.remember(folder: url)
                _ = url.startAccessingSecurityScopedResource()
                chosen = url.path
            }

            self.answer(chosen)
        }
    }

    /// Releases a waiting `--pick-folder` helper when the app quits under it.
    func cancel() {
        if isPicking {
            answer("")
        }
    }

    private func answer(_ path: String) {
        try? path.write(
            to: Sandbox.dataDirectory.appendingPathComponent(Sandbox.responseName),
            atomically: true,
            encoding: .utf8
        )
    }
}
