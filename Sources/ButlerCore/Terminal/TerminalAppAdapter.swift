import AppKit
import Foundation

/// Runs local helper commands (`osascript`, `ps`, `lsof`) cleanly off the main actor.
public enum LocalProcessRunner {
    public static func run(_ executable: String, _ arguments: [String]) async -> Bool {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do { try process.run() } catch { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value
    }

    public static func capture(_ executable: String, _ arguments: [String], timeout: TimeInterval = 10,
                               acceptedCodes: Set<Int32> = [0], directory: URL? = nil) -> String? {
        let process = Process()
        guard !Task.isCancelled else { return nil }
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return nil }

        // Descendants can keep stdout open after the helper exits.
        let deadline = DispatchTime.now() + timeout
        defer {
            try? output.fileHandleForReading.close()
            if process.isRunning { process.terminate() }
        }
        var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 32768)
        while true {
            let now = DispatchTime.now()
            guard !Task.isCancelled, now < deadline else { return nil }
            let remaining = deadline.uptimeNanoseconds - now.uptimeNanoseconds
            let ready = poll(&descriptor, 1, Int32(min(100, remaining / 1_000_000 + 1)))
            if ready == 0 { continue }
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { return nil }
            let count = Darwin.read(descriptor.fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { return nil }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        // A helper may close stdout before it exits. Keep that wait cancellable too.
        while done.wait(timeout: min(deadline, .now() + .milliseconds(100))) == .timedOut {
            guard !Task.isCancelled, DispatchTime.now() < deadline else { return nil }
        }
        guard !Task.isCancelled else { return nil }
        guard process.terminationReason == .exit && acceptedCodes.contains(process.terminationStatus) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

/// macOS `Terminal.app` implementation of `TerminalAdapter` scoped strictly to `claude` sessions.
public struct TerminalAppAdapter: TerminalAdapter {
    public let adapterID = "com.apple.Terminal"
    public let displayName = "Terminal"

    private struct ProcessEntry {
        let pid: Int32
        let parent: Int32
        let tty: String
        let name: String
    }

    public init() {}

    public func isInstalled() -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: adapterID) != nil
    }

    public func discoverSessions() async -> [TerminalSessionInfo] {
        let terminalPIDs = await MainActor.run {
            Set(NSRunningApplication.runningApplications(withBundleIdentifier: adapterID).map(\.processIdentifier))
        }
        guard !Task.isCancelled, !terminalPIDs.isEmpty else { return [] }

        let scan = Task.detached(priority: .utility) { () -> [TerminalSessionInfo] in
            guard let listing = LocalProcessRunner.capture("/bin/ps", ["-ww", "-axo", "pid=,ppid=,tty=,comm="]) else {
                return []
            }
            let entries = listing.split(separator: "\n").compactMap { line -> ProcessEntry? in
                let fields = line.split(maxSplits: 3, whereSeparator: \.isWhitespace)
                guard fields.count == 4,
                      let pid = Int32(fields[0]),
                      let parent = Int32(fields[1]),
                      fields[2].hasPrefix("ttys") else {
                    return nil
                }
                let executableName = URL(fileURLWithPath: fields[3].trimmingCharacters(in: .whitespaces)).lastPathComponent
                return ProcessEntry(pid: pid, parent: parent, tty: String(fields[2]), name: executableName)
            }

            let tabs = entries.filter { terminalPIDs.contains($0.parent) && $0.name == "login" }
            let byTTY = Dictionary(grouping: entries, by: \.tty)
            let matches = tabs.compactMap { tab -> (ProcessEntry, ProcessEntry)? in
                guard let claude = byTTY[tab.tty]?.last(where: { $0.name == "claude" }) else { return nil }
                return (tab, claude)
            }
            let directories = Self.workingDirectories(for: Set(matches.map { $0.1.pid }))
            return matches.map { tab, claude in
                TerminalSessionInfo(
                    loginPID: tab.pid,
                    ttyDevice: "/dev/\(tab.tty)",
                    toolTitle: "Claude Code",
                    workingDirectory: directories[claude.pid]
                )
            }
            .sorted { $0.ttyDevice < $1.ttyDevice }
        }
        return await withTaskCancellationHandler {
            await scan.value
        } onCancel: {
            scan.cancel()
        }
    }

    public func focusSession(_ session: TerminalSessionInfo) async -> Bool {
        let script = """
        on run arguments
            set targetTTY to item 1 of arguments
            tell application id "com.apple.Terminal"
                repeat with terminalWindow in windows
                    repeat with terminalTab in tabs of terminalWindow
                        if tty of terminalTab is targetTTY then
                            set miniaturized of terminalWindow to false
                            set selected of terminalTab to true
                            set index of terminalWindow to 1
                            activate
                            return
                        end if
                    end repeat
                end repeat
            end tell
            error "Terminal tab no longer exists" number -1728
        end run
        """
        return await LocalProcessRunner.run("/usr/bin/osascript", ["-e", script, session.ttyDevice])
    }

    public func launch(_ request: TerminalLaunchRequest) async -> Bool {
        let command = ClaudeLauncher.shellCommand(for: request)
        let script = """
        on run arguments
            set launchCommand to item 1 of arguments
            tell application id "com.apple.Terminal"
                activate
                do script launchCommand
            end tell
        end run
        """
        return await LocalProcessRunner.run("/usr/bin/osascript", ["-e", script, command])
    }

    private static func workingDirectories(for pids: Set<Int32>) -> [Int32: String] {
        guard !pids.isEmpty,
              let listing = LocalProcessRunner.capture(
                "/usr/sbin/lsof",
                ["-a", "-p", pids.map(String.init).joined(separator: ","), "-d", "cwd", "-Fpfn"]
              ) else {
            return [:]
        }
        var result: [Int32: String] = [:]
        var currentPID: Int32?
        for line in listing.split(separator: "\n") {
            if line.first == "p" {
                currentPID = Int32(line.dropFirst())
            } else if line.first == "n", let pid = currentPID {
                result[pid] = String(line.dropFirst())
            }
        }
        return result
    }
}
