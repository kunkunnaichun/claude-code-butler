import Foundation
import Testing
@testable import ButlerCore

@Suite("M1 Core Foundation")
struct CoreFoundationTests {
    @Test("AppConfig has clean isolated defaults and configured GitHub repository")
    func appConfigDefaults() {
        let config = AppConfig.current
        #expect(!config.bundleIdentifier.hasPrefix("local."))
        #expect(config.bundleIdentifier.split(separator: ".").count >= 3)
        #expect(config.displayName == "Claude Code 管家")
        #expect(config.minimumMacOSVersion == "26.0")
        #expect(config.update.isConfigured)
    }

    @Test("UpdateConfig validates owner/repo format")
    func updateConfigValidation() {
        let invalid = UpdateConfig(githubRepository: "only-name", ed25519PublicKeyBase64: nil)
        #expect(!invalid.isConfigured)

        let valid = UpdateConfig(githubRepository: "example/claude-code-butler", ed25519PublicKeyBase64: nil)
        #expect(valid.isConfigured)
    }

    @Test("StoragePaths separates persistent user data from disposable caches")
    func storagePathsSeparation() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-paths-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let paths = StoragePaths(
            bundleIdentifier: "io.github.test.butler",
            homeDirectory: tempRoot
        )
        try paths.ensureDirectories()

        #expect(paths.routesFileURL.path.contains("Application Support/io.github.test.butler/routes.json"))
        #expect(paths.healthCacheFileURL.path.contains("Caches/io.github.test.butler/route-health.json"))
        #expect(paths.updateCacheFileURL.path.contains("Caches/io.github.test.butler/update-cache.json"))
        #expect(FileManager.default.fileExists(atPath: paths.applicationSupportDirectory.path))
        #expect(FileManager.default.fileExists(atPath: paths.cachesDirectory.path))
    }

    @Test("Bundled ModelCatalog loads and formats display names cleanly")
    func modelCatalogLoadsAndFormats() {
        let catalog = ModelCatalog.loadBundled()
        #expect(catalog != nil)
        #expect(catalog?.schemaVersion == DataSchema.currentVersion)
        #expect((catalog?.families.count ?? 0) >= 3)
        #expect((catalog?.allModels.count ?? 0) >= 5)

        #expect(ModelCatalog.formatDisplayName("claude-sonnet-4-6") == "Sonnet 4.6")
        #expect(ModelCatalog.formatDisplayName("claude-opus-5-5") == "Opus 5.5")
        #expect(ModelCatalog.formatDisplayName("claude-fable-5") == "Fable 5")
    }
}
