import Foundation

public struct UpdateRelease: Sendable, Equatable, Codable {
    public let version: String
    public let tagName: String
    public let title: String
    public let releaseNotes: String
    public let publishedAt: Date?
    public let htmlURL: URL
    public let archiveURL: URL?
    public let checksumURL: URL?
    public let signatureURL: URL?

    public init(
        version: String,
        tagName: String,
        title: String,
        releaseNotes: String,
        publishedAt: Date?,
        htmlURL: URL,
        archiveURL: URL? = nil,
        checksumURL: URL? = nil,
        signatureURL: URL? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.releaseNotes = releaseNotes
        self.publishedAt = publishedAt
        self.htmlURL = htmlURL
        self.archiveURL = archiveURL
        self.checksumURL = checksumURL
        self.signatureURL = signatureURL
    }
}

public enum UpdateCheckOutcome: Sendable, Equatable {
    case notConfigured
    case upToDate(currentVersion: String)
    case updateAvailable(UpdateRelease)
    case failed(message: String)
}

/// Decouples update UI from backend hosting (GitHub Releases in M3, or static manifest / Sparkle later).
public protocol UpdateProvider: Sendable {
    func checkForUpdates(currentVersion: String) async -> UpdateCheckOutcome
}
