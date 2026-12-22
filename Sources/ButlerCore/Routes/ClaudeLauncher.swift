import Foundation

/// Builds isolated launch requests for the `claude` CLI without relying on Python.
public enum ClaudeLauncher {
    public static func findExecutable(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environmentPATH: String? = ProcessInfo.processInfo.environment["PATH"],
        fileManager: FileManager = .default
    ) -> String? {
        var candidates: [String] = [
            homeDirectory.appendingPathComponent(".local/bin/claude").path,
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude"
        ]
        if let environmentPATH {
            for dir in environmentPATH.split(separator: ":") where !dir.isEmpty {
                candidates.append(URL(fileURLWithPath: String(dir)).appendingPathComponent("claude").path)
            }
        }
        return candidates.first { fileManager.isExecutableFile(atPath: $0) }
    }

    /// Writes a restrictive `0600` temporary settings file and returns a `TerminalLaunchRequest`.
    /// Callers can schedule cleanup of `settingsFileURL` after the CLI exits.
    public static func prepareLaunch(
        executablePath: String,
        route: ResolvedRoute,
        modelOverride: String? = nil,
        enable1M: Bool = false,
        continueSession: Bool = false,
        workingDirectory: String? = nil,
        tempDirectory: URL = FileManager.default.temporaryDirectory,
        fileManager: FileManager = .default
    ) throws -> (request: TerminalLaunchRequest, settingsFileURL: URL) {
        var payload = route.credentials.rawSettings
        var envObject = payload["env"]?.objectValue ?? [:]
        for (key, value) in route.credentials.extraEnv {
            envObject[key] = .string(value)
        }
        envObject["ANTHROPIC_BASE_URL"] = .string(route.credentials.baseURL)
        if !route.credentials.apiKey.isEmpty {
            envObject["ANTHROPIC_API_KEY"] = .string(route.credentials.apiKey)
        }
        if !route.credentials.authToken.isEmpty {
            envObject["ANTHROPIC_AUTH_TOKEN"] = .string(route.credentials.authToken)
        }
        if envObject["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] == nil {
            envObject["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = .string("1")
        }

        let chosenModel = (modelOverride ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !chosenModel.isEmpty && chosenModel.lowercased() != "auto" {
            payload["model"] = .string(chosenModel)
            envObject["ANTHROPIC_MODEL"] = .string(chosenModel)
        }
        payload["env"] = .object(envObject)

        let launchDir = tempDirectory.appendingPathComponent("claude-code-butler-\(UUID().uuidString)", isDirectory: true)
        let settingsFileURL = launchDir.appendingPathComponent("settings.json", isDirectory: false)
        try AtomicFileWriter.writeJSON(payload, to: settingsFileURL, fileManager: fileManager)

        var arguments = ["--settings", settingsFileURL.path]
        if enable1M && !chosenModel.lowercased().contains("[1m]") {
            arguments.append(contentsOf: ["--betas", RouteProber.context1MBeta])
        }
        if continueSession {
            arguments.append("--continue")
        }

        let validCWD: String?
        if let workingDirectory, !workingDirectory.isEmpty {
            var isDir: ObjCBool = false
            validCWD = fileManager.fileExists(atPath: workingDirectory, isDirectory: &isDir) && isDir.boolValue
                ? workingDirectory
                : nil
        } else {
            validCWD = nil
        }

        let request = TerminalLaunchRequest(
            executablePath: executablePath,
            environment: [:],
            arguments: arguments,
            workingDirectory: validCWD
        )
        return (request, settingsFileURL)
    }

    public static func shellCommand(for request: TerminalLaunchRequest) -> String {
        var parts: [String] = []
        if let cwd = request.workingDirectory, !cwd.isEmpty {
            parts.append("cd \(posixQuote(cwd)) &&")
        }
        for (key, value) in request.environment.sorted(by: { $0.key < $1.key }) {
            parts.append("\(key)=\(posixQuote(value))")
        }
        parts.append(posixQuote(request.executablePath))
        for arg in request.arguments {
            parts.append(posixQuote(arg))
        }
        return parts.joined(separator: " ")
    }

    public static func posixQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
