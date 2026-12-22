import Foundation

public enum DataSchema {
    public static let currentVersion = 1
}

/// Separates persistent user data (`Application Support`) from disposable caches (`Caches`).
public struct StoragePaths: Sendable, Equatable {
    public let bundleIdentifier: String
    public let applicationSupportDirectory: URL
    public let cachesDirectory: URL
    public let claudeProjectsDirectory: URL
    public let optionalCCSwitchDatabaseURL: URL

    public var routesFileURL: URL {
        applicationSupportDirectory.appendingPathComponent("routes.json", isDirectory: false)
    }

    public var settingsFileURL: URL {
        applicationSupportDirectory.appendingPathComponent("settings.json", isDirectory: false)
    }

    public var modelCatalogOverrideURL: URL {
        applicationSupportDirectory.appendingPathComponent("models.json", isDirectory: false)
    }

    public var remoteModelCatalogCacheURL: URL {
        cachesDirectory.appendingPathComponent("remote-models.json", isDirectory: false)
    }

    public var remoteModelCatalogMetaURL: URL {
        cachesDirectory.appendingPathComponent("remote-models-meta.json", isDirectory: false)
    }

    public var healthCacheFileURL: URL {
        cachesDirectory.appendingPathComponent("route-health.json", isDirectory: false)
    }

    public var updateCacheFileURL: URL {
        cachesDirectory.appendingPathComponent("update-cache.json", isDirectory: false)
    }

    public init(
        bundleIdentifier: String = AppConfig.current.bundleIdentifier,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationSupportBase: URL? = nil,
        cachesBase: URL? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier

        let appSupportRoot = applicationSupportBase
            ?? homeDirectory.appendingPathComponent("Library/Application Support", isDirectory: true)
        let cachesRoot = cachesBase
            ?? homeDirectory.appendingPathComponent("Library/Caches", isDirectory: true)

        self.applicationSupportDirectory = appSupportRoot.appendingPathComponent(bundleIdentifier, isDirectory: true)
        self.cachesDirectory = cachesRoot.appendingPathComponent(bundleIdentifier, isDirectory: true)
        self.claudeProjectsDirectory = homeDirectory.appendingPathComponent(".claude/projects", isDirectory: true)
        self.optionalCCSwitchDatabaseURL = homeDirectory.appendingPathComponent(".cc-switch/cc-switch.db", isDirectory: false)
    }

    public func ensureDirectories(fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: applicationSupportDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: cachesDirectory, withIntermediateDirectories: true)
    }
}
