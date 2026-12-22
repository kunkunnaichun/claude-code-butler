import Foundation

public struct UpdateConfig: Sendable, Equatable {
    /// GitHub repository in `owner/repo` format. Leave `nil` until a public repository is configured.
    public let githubRepository: String?
    /// Base64-encoded CryptoKit Curve25519 public key used to verify release archives.
    public let ed25519PublicKeyBase64: String?
    /// Automatic background update check interval in seconds.
    public let checkIntervalSeconds: TimeInterval

    public init(
        githubRepository: String?,
        ed25519PublicKeyBase64: String?,
        checkIntervalSeconds: TimeInterval = 6 * 3600
    ) {
        self.githubRepository = githubRepository
        self.ed25519PublicKeyBase64 = ed25519PublicKeyBase64
        self.checkIntervalSeconds = checkIntervalSeconds
    }

    public var isConfigured: Bool {
        guard let repo = githubRepository?.trimmingCharacters(in: .whitespacesAndNewlines),
              !repo.isEmpty else {
            return false
        }
        return repo.split(separator: "/").count == 2
    }
}

/// Single source of truth for app identity, version, and update configuration.
public struct AppConfig: Sendable, Equatable {
    public let bundleIdentifier: String
    public let displayName: String
    public let shortVersion: String
    public let buildNumber: String
    public let minimumMacOSVersion: String
    public let update: UpdateConfig

    public init(
        bundleIdentifier: String,
        displayName: String,
        shortVersion: String,
        buildNumber: String,
        minimumMacOSVersion: String,
        update: UpdateConfig
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.shortVersion = shortVersion
        self.buildNumber = buildNumber
        self.minimumMacOSVersion = minimumMacOSVersion
        self.update = update
    }

    public static let current = AppConfig(
        bundleIdentifier: "io.github.claudecodebutler.app",
        displayName: "Claude Code 管家",
        shortVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.0",
        buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "5",
        minimumMacOSVersion: "26.0",
        update: UpdateConfig(
            githubRepository: "kunkunnaichun/claude-code-butler",
            ed25519PublicKeyBase64: "PdQeeDRcHSVzzD9VfujV9ktdXZ1qCBUAlZ6VcJ8/uJM=",
            checkIntervalSeconds: 6 * 3600
        )
    )
}
