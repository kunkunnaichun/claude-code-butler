import Darwin
import Foundation

public struct UpgradeFailure: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

public struct PreparedUpgrade: Sendable {
    let folder: URL
    let candidate: URL
    let target: URL
    let currentVersion: String
    let version: String

    public func discard() { try? FileManager.default.removeItem(at: folder) }

    // Keep the old bundle until the new process has initialized its menu and capsule.
    public func install() throws {
        try exchangeAndLaunch { try Self.launch($0, version: version) }
    }

    func exchangeAndLaunch(_ launch: (URL) throws -> Void) throws {
        let lock = open(target.deletingLastPathComponent().path, O_RDONLY | O_CLOEXEC)
        guard lock >= 0 else { discard(); throw UpgradeFailure(L("无法访问安装目录", "Cannot access the installation folder.")) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            discard()
            throw UpgradeFailure(L("正在安装其他更新，请稍后重试", "Another update is running. Try again later."))
        }
        func swap() -> Bool {
            renameatx_np(AT_FDCWD, target.path, AT_FDCWD, candidate.path, UInt32(RENAME_SWAP)) == 0
        }
        guard AppUpdater.matches(target, version: currentVersion),
              AppUpdater.matches(candidate, version: version), swap() else {
            discard()
            throw UpgradeFailure(L("应用已变化或目录不可写，请检查安装位置", "App changed or folder is read-only. Check installation location."))
        }
        do {
            try launch(target)
        } catch {
            guard swap() else { throw UpgradeFailure(L("恢复失败，旧版保存在 ", "Recovery failed. Previous version saved at ") + candidate.path) }
            discard()
            throw UpgradeFailure(L("新版未能启动，已恢复旧版", "Could not start the update. Previous version restored."))
        }
        discard()
    }

    private static func launch(_ url: URL, version: String) throws {
        let child = Process()
        let output = Pipe()
        child.executableURL = url.appendingPathComponent("Contents/MacOS/ClaudeCodeButler")
        child.arguments = ["--updated-launch"]
        child.standardOutput = output
        child.standardInput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        child.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        try child.run()
        let input = output.fileHandleForReading
        var fd = pollfd(fd: input.fileDescriptor, events: Int16(POLLIN), revents: 0)
        let ready = Data(("ready:" + version).utf8)
        // One atomic pipe write. Foundation read(upToCount:) can wait for EOF on a live child.
        var bytes = [UInt8](repeating: 0, count: 256)
        guard poll(&fd, 1, 20000) > 0,
              Darwin.read(fd.fd, &bytes, 256) == ready.count,
              bytes.prefix(ready.count).elementsEqual(ready), child.isRunning else {
            if child.isRunning { child.terminate() }
            throw UpgradeFailure(L("启动确认超时", "Launch confirmation timed out."))
        }
    }
}

public enum AppUpdater {
    static func matches(_ app: URL, version: String) -> Bool {
        guard app.pathExtension == "app",
              (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }
        return info["CFBundleIdentifier"] as? String == AppConfig.current.bundleIdentifier
            && info["CFBundleExecutable"] as? String == "ClaudeCodeButler"
            && info["CFBundleShortVersionString"] as? String == version
    }

    static func run(_ path: String, _ args: [String], timeout: Double = 30) throws -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if p.isRunning { p.terminate() }
        }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    static func assetName(_ version: String, current: String) throws -> String {
        guard version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              let next = SemanticVersion(parsing: version), next.description == version,
              let previous = SemanticVersion(parsing: current), next > previous else {
            throw UpgradeFailure(L("版本号无效或不是更新版本", "Version invalid or already installed."))
        }
        return "ClaudeCodeButler-\(version)-arm64.zip"
    }

    public static func prepare(version: String, current: String, target: URL) async throws -> PreparedUpgrade {
        let fm = FileManager.default
        let config = AppConfig.current.update
        let name = try assetName(version, current: current)
        guard let repo = config.githubRepository, let key = config.ed25519PublicKeyBase64,
              matches(target, version: current), !target.path.contains("/AppTranslocation/") else {
            throw UpgradeFailure(L("请将应用移到可写的本地目录后重试", "Move the app to a writable local folder."))
        }
        let folder = target.deletingLastPathComponent().appendingPathComponent(".butler-" + UUID().uuidString)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        } catch { throw UpgradeFailure(L("安装目录不可写，请将应用移到个人应用程序目录", "Read-only folder. Move the app to your Applications folder.")) }
        do {
            let files = [name, name + ".sha256", name + ".sig"]
            let tag = "v" + version
            var downloaded = false
            if let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: fm.isExecutableFile) {
                let args = ["release", "download", tag, "--repo", "github.com/" + repo, "--dir", folder.path]
                downloaded = (try? run(gh, args + files.flatMap { ["--pattern", $0] }, timeout: 120)) == true
            }
            if !downloaded {
                for file in files {
                    guard let url = URL(string: "https://github.com/\(repo)/releases/download/\(tag)/\(file)") else {
                        throw UpgradeFailure(L("下载地址无效", "Invalid download URL."))
                    }
                    let (data, response) = try await URLSession.shared.data(from: url)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        throw UpgradeFailure(L("下载失败，请检查网络和 GitHub CLI 登录状态", "Download failed. Check your connection and GitHub CLI login."))
                    }
                    try data.write(to: folder.appendingPathComponent(file), options: .atomic)
                }
            }
            let archive = folder.appendingPathComponent(name)
            let data = try Data(contentsOf: archive)
            let hashes = try String(contentsOf: archive.appendingPathExtension("sha256"), encoding: .utf8)
            guard let hash = ReleaseVerifier.parseChecksum(in: hashes, matchingFileName: name) else {
                throw UpgradeFailure(L("缺少对应的 SHA-256 校验值", "Missing SHA-256 checksum."))
            }
            do {
                try ReleaseVerifier.verifySHA256(archiveData: data, expectedHex: hash)
                try ReleaseVerifier.verifyEd25519(archiveData: data,
                    signatureData: Data(contentsOf: archive.appendingPathExtension("sig")), publicKeyBase64: key)
            } catch { throw UpgradeFailure(L("校验或签名不匹配，已停止更新", "Checksum or signature mismatch. Update stopped.")) }
            let candidate = folder.appendingPathComponent("Claude Code 管家.app")
            guard try run("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path]),
                  matches(candidate, version: version),
                  try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", candidate.path]),
                  try run(candidate.appendingPathComponent("Contents/MacOS/ClaudeCodeButler").path,
                          ["--check-first-run"]) else {
                throw UpgradeFailure(L("新版应用未通过安装前检查", "New app failed preflight checks."))
            }
            return PreparedUpgrade(folder: folder, candidate: candidate, target: target,
                                   currentVersion: current, version: version)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }
}
