import Darwin
import Foundation

actor ServerLifecycle {
    private static let maxServerLogBytes: UInt64 = 20 * 1024 * 1024

    private var ownedProcess: Process?
    private let dataDirectory: URL
    private let releaseBinary: URL

    init(dataDirectory: URL, releaseBinary: URL) {
        self.dataDirectory = dataDirectory
        self.releaseBinary = releaseBinary
    }

    func isPortListening(_ port: Int) -> Bool {
        #if APP_STORE
        return Sandbox.isListening(port: port)
        #else
        return !listenerPIDs(on: port).isEmpty
        #endif
    }

    func start(port: Int) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: releaseBinary.path) else {
            launcherLog("Server start failed: release binary is not executable at \(releaseBinary.path)")
            return false
        }

        do {
            try FileManager.default.createDirectory(
                at: dataDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            launcherLog("Server start failed: could not create data directory \(dataDirectory.path): \(error)")
            return false
        }

        let process = Process()
        process.executableURL = releaseBinary
        process.arguments = ["start"]
        process.currentDirectoryURL = dataDirectory
        process.environment = releaseEnvironment(port: port)

        if let logHandle = openServerLog() {
            process.standardOutput = logHandle
            process.standardError = logHandle
        }

        do {
            try process.run()
            ownedProcess = process
            launcherLog("Server process started on port \(port)")
            return true
        } catch {
            launcherLog("Server start failed: \(error)")
            return false
        }
    }

    func waitUntilReady(url: URL, attempts: Int, intervalNanos: UInt64) async -> Bool {
        for _ in 0..<attempts {
            if await isServerReady(url: url) {
                return true
            }
            try? await Task.sleep(nanoseconds: intervalNanos)
        }
        return false
    }

    func shutdown(port: Int) async {
        #if APP_STORE
        // Sandbox: no `lsof`, no signalling foreign processes and no
        // distributed Erlang. `bin/… start` execs into the BEAM, which stops
        // the applications cleanly on SIGTERM.
        await terminateOwnedProcess(grace: 10)
        #else
        stopRelease(port: port)
        await waitUntilPortClosed(port, timeout: 10)
        await terminateOwnedProcess(grace: 3)
        await killListenersOnPort(port)
        #endif
    }

    private func waitUntilPortClosed(_ port: Int, timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
            if !isPortListening(port) {
                return
            }

            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func stopRelease(port: Int) {
        guard isPortListening(port) else { return }

        let process = Process()
        process.executableURL = releaseBinary
        process.arguments = ["stop"]
        process.currentDirectoryURL = dataDirectory
        process.environment = releaseEnvironment(port: port)
        process.standardOutput = Pipe()
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            // Fall back to port/PID termination below.
        }
    }

    private func terminateOwnedProcess(grace: TimeInterval) async {
        guard let process = ownedProcess, process.isRunning else { return }

        process.terminate()
        let deadline = Date().addingTimeInterval(grace)

        while process.isRunning && Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        if process.isRunning {
            launcherLog("Server ignored SIGTERM for \(Int(grace))s; killing it")
            kill(process.processIdentifier, SIGKILL)
        } else {
            launcherLog("Server process exited with status \(process.terminationStatus)")
        }
    }

    private func killListenersOnPort(_ port: Int) async {
        let pids = listenerPIDs(on: port)
        guard !pids.isEmpty else { return }

        for pid in pids {
            kill(pid, SIGTERM)
        }

        let deadline = Date().addingTimeInterval(3)

        while Date() < deadline {
            if listenerPIDs(on: port).isEmpty {
                return
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        for pid in listenerPIDs(on: port) {
            kill(pid, SIGKILL)
        }
    }

    /// Whether the server on `port` is this app's and not another program's.
    func isOwnServer(port: Int) async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/torrents") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "x-elixir-torrent") == "1"
        } catch {
            return false
        }
    }

    private func isServerReady(url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.timeoutInterval = 2

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return http.statusCode < 500
        } catch {
            return false
        }
    }

    private func releaseEnvironment(port: Int) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PHX_SERVER"] = "true"
        environment["ELIXIR_TORRENT_DESKTOP"] = "1"
        environment["PORT"] = String(port)

        // Expose ourselves to the release so the DefaultHandler and folder
        // pickers can shell back into this bundle instead of reaching for
        // Finder/Explorer.
        if let launcher = Bundle.main.executablePath {
            environment["ELIXIR_TORRENT_LAUNCHER"] = launcher
        }

        #if APP_STORE
            environment["ELIXIR_TORRENT_SANDBOX"] = "1"
            environment["ELIXIR_TORRENT_SYSTEM_LANGUAGES"] =
                Locale.preferredLanguages.joined(separator: ",")
            // `HOME` is the container here; its `Downloads` links to the real one.
            environment["ELIXIR_TORRENT_DOWNLOADS"] =
                URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Downloads")
                .resolvingSymlinksInPath()
                .path
            environment["ELIXIR_TORRENT_APP_NAME"] =
                Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            environment["ELIXIR_TORRENT_LAUNCHER"] = Sandbox.helperPath
            // The bundle is read-only and there is no epmd in the sandbox.
            environment["RELEASE_TMP"] = dataDirectory.appendingPathComponent("tmp").path
            environment["RELEASE_DISTRIBUTION"] = "none"
        #endif

        return environment
    }

    private func openServerLog() -> FileHandle? {
        let logURL = dataDirectory.appendingPathComponent("server.log")

        rotateServerLogIfNeeded(at: logURL)

        do {
            if !FileManager.default.fileExists(atPath: logURL.path) {
                FileManager.default.createFile(atPath: logURL.path, contents: nil)
            }

            let handle = try FileHandle(forWritingTo: logURL)
            handle.seekToEndOfFile()
            // The child shares this open file description. O_APPEND keeps its
            // writes at the end of the file, so truncating `server.log` in place
            // (Settings > Delete log files) does not leave a NUL-filled gap.
            _ = fcntl(handle.fileDescriptor, F_SETFL, O_APPEND)
            return handle
        } catch {
            launcherLog("Could not open server log at \(logURL.path): \(error)")
            return nil
        }
    }

    /// The release appends to `server.log` for the life of the install, so
    /// without this the file grows without bound. Rotating only at launch is
    /// enough: the running server holds the descriptor, and renaming a file
    /// out from under an open descriptor would leave the new one empty.
    private func rotateServerLogIfNeeded(at logURL: URL) {
        let manager = FileManager.default

        guard
            let attributes = try? manager.attributesOfItem(atPath: logURL.path),
            let size = attributes[.size] as? UInt64,
            size >= Self.maxServerLogBytes
        else {
            return
        }

        let rotatedURL = logURL.appendingPathExtension("1")

        do {
            if manager.fileExists(atPath: rotatedURL.path) {
                try manager.removeItem(at: rotatedURL)
            }

            try manager.moveItem(at: logURL, to: rotatedURL)
            launcherLog("Rotated server log at \(size) bytes to \(rotatedURL.lastPathComponent)")
        } catch {
            launcherLog("Could not rotate server log at \(logURL.path): \(error)")
        }
    }

    private func listenerPIDs(on port: Int) -> [pid_t] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-tiTCP:\(port)", "-sTCP:LISTEN"]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return []
        }

        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return [] }

        return output
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
    }
}
