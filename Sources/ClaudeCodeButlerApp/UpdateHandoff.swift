import AppKit
import ButlerCore
import Darwin

/// A successful swap is irreversible from the old UI. Do not leave an
/// interactive-dismiss-disabled sheet holding the old process open.
struct UpdateHandoff: Sendable {
    let parent: pid_t
    let stage: URL
    let target: URL

    @MainActor static func finishCurrentProcess() {
        // Allow normal termination and delegate cleanup first. The sheet or
        // another AppKit modal session can defer or cancel termination.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            Darwin._exit(EXIT_SUCCESS)
        }
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        NSApp.terminate(nil)
    }

    // 0.2.2/3 only request termination. Capture the identity of the direct
    // updater while its previous executable still exists in the swap folder.
    static func legacyParent() -> Self? {
        let pid = getppid()
        guard pid > 1, isatty(STDOUT_FILENO) == 0 else { return nil }
        var metadata = stat()
        guard fstat(STDOUT_FILENO, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFIFO else { return nil }
        var path = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        let executable = URL(fileURLWithPath: String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
        let target = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard let stage = legacyStage(executable: executable, target: target) else { return nil }
        return Self(parent: pid, stage: stage, target: target)
    }

    static func legacyStage(executable: URL, target: URL) -> URL? {
        let old = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let stage = old.deletingLastPathComponent()
        let folder = stage.lastPathComponent
        guard folder.hasPrefix(".butler-"), UUID(uuidString: String(folder.dropFirst(8))) != nil,
              stage.deletingLastPathComponent().resolvingSymlinksInPath().path == target.deletingLastPathComponent().resolvingSymlinksInPath().path,
              old.lastPathComponent == "Claude Code 管家.app",
              executable.path == old.appendingPathComponent("Contents/MacOS/ClaudeCodeButler").path,
              let data = try? Data(contentsOf: old.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == AppConfig.current.bundleIdentifier,
              info["CFBundleExecutable"] as? String == "ClaudeCodeButler",
              let version = info["CFBundleShortVersionString"] as? String,
              ["0.2.2", "0.2.3"].contains(version) else { return nil }
        return stage
    }

    func retireAfterCommit() {
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
            // Stage deletion alone also happens on rollback. Verify the
            // installed executable is still ours before retiring the parent.
            guard !FileManager.default.fileExists(atPath: stage.path),
                  let running = Bundle.main.executableURL,
                  let installed = try? Data(contentsOf: target.appendingPathComponent("Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: installed, format: nil) as? [String: Any],
                  info["CFBundleIdentifier"] as? String == AppConfig.current.bundleIdentifier,
              info["CFBundleExecutable"] as? String == "ClaudeCodeButler",
                  info["CFBundleShortVersionString"] as? String == AppConfig.current.shortVersion,
                  running.resolvingSymlinksInPath().path == target.appendingPathComponent("Contents/MacOS/ClaudeCodeButler").path,
                  getppid() == parent else { return }
            _ = Darwin.kill(parent, SIGTERM)
        }
    }
}
