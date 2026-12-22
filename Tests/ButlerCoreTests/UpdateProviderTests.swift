import CryptoKit
import Foundation
import Testing
@testable import ButlerCore

@Suite("M3 Updates and Verification")
struct UpdateProviderTests {
    @Test("A private or missing release cannot be reported as current")
    func inaccessibleRelease() async {
        let client = MockHTTPClient { _ in HTTPResponseData(statusCode: 404, body: Data()) }
        let result = await GitHubReleaseUpdateProvider(httpClient: client).checkForUpdates(currentVersion: "0.1.0")
        guard case .failed = result else { Issue.record("Expected access failure"); return }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_LIVE_RELEASE"] != nil))
    func checkPublishedRelease() async throws {
        let version = try #require(ProcessInfo.processInfo.environment["BUTLER_LIVE_RELEASE"])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let provider = GitHubReleaseUpdateProvider(cacheStore: UpdateCacheStore(paths: StoragePaths(homeDirectory: root)))
        let result = await provider.checkForUpdates(currentVersion: "0.1.0")
        guard case .updateAvailable(let release) = result else {
            Issue.record("Expected available release, got \(result)")
            return
        }
        #expect(release.version == version)
        #expect(release.archiveURL?.lastPathComponent == "ClaudeCodeButler-\(version)-arm64.zip")
        let latest = await provider.checkForUpdates(currentVersion: version)
        #expect(latest == .upToDate(currentVersion: version))
    }

    @Test("SemanticVersion parses tags and compares pre-releases properly")
    func semanticVersionComparison() {
        #expect(SemanticVersion(parsing: "v1.2.3") == SemanticVersion(major: 1, minor: 2, patch: 3))
        #expect(SemanticVersion(parsing: "0.2.0")! > SemanticVersion(parsing: "0.1.9")!)
        #expect(SemanticVersion(parsing: "1.0.0-alpha.1")! < SemanticVersion(parsing: "1.0.0-beta.1")!)
        #expect(SemanticVersion(parsing: "1.0.0-beta.1")! < SemanticVersion(parsing: "1.0.0")!)
        #expect(SemanticVersion(parsing: "not-a-version") == nil)
    }

    @Test("GitHubReleaseUpdateProvider detects newer release, caches ETag on 304, and honors skippedVersion")
    func githubUpdateCheckAndETag() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-upd-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = UpdateCacheStore(paths: StoragePaths(bundleIdentifier: "io.github.test.butler", homeDirectory: root))
        let config = UpdateConfig(githubRepository: "example/claude-code-butler", ed25519PublicKeyBase64: nil)

        let payload = """
        {
          "tag_name": "v0.3.0",
          "name": "Polish release",
          "body": "Bug fixes and Liquid Glass polish.",
          "published_at": "2026-12-23T00:00:00Z",
          "html_url": "https://github.com/example/claude-code-butler/releases/tag/v0.3.0",
          "assets": [
            {"name": "Clawd-Icons.zip", "browser_download_url": "https://github.com/example/Clawd-Icons.zip"},
            {"name": "ClaudeCodeButler-0.3.0-arm64.zip", "browser_download_url": "https://github.com/example/claude-code-butler/releases/download/v0.3.0/ClaudeCodeButler-0.3.0-arm64.zip"},
            {"name": "SHA256SUMS.txt", "browser_download_url": "https://github.com/example/claude-code-butler/releases/download/v0.3.0/SHA256SUMS.txt"},
            {"name": "ClaudeCodeButler-0.3.0.zip.sig", "browser_download_url": "https://github.com/example/claude-code-butler/releases/download/v0.3.0/ClaudeCodeButler-0.3.0.zip.sig"}
          ]
        }
        """

        let firstClient = MockHTTPClient { _ in
            HTTPResponseData(statusCode: 200, body: Data(payload.utf8), headers: ["etag": "\"abc123\""])
        }
        let provider = GitHubReleaseUpdateProvider(config: config, httpClient: firstClient, cacheStore: cache)
        let first = await provider.checkForUpdates(currentVersion: "0.1.0")
        guard case .updateAvailable(let release) = first else {
            Issue.record("Expected updateAvailable, got \(first)")
            return
        }
        #expect(release.version == "0.3.0")
        #expect(release.archiveURL?.lastPathComponent == "ClaudeCodeButler-0.3.0-arm64.zip")
        #expect(release.checksumURL != nil)
        #expect(release.signatureURL != nil)

        // Second request sends If-None-Match and receives 304
        let notModifiedClient = MockHTTPClient { req in
            #expect(req.value(forHTTPHeaderField: "If-None-Match") == "\"abc123\"")
            return HTTPResponseData(statusCode: 304, body: Data())
        }
        let cachedProvider = GitHubReleaseUpdateProvider(config: config, httpClient: notModifiedClient, cacheStore: cache)
        let second = await cachedProvider.checkForUpdates(currentVersion: "0.1.0")
        guard case .updateAvailable(let cachedRelease) = second else {
            Issue.record("Expected cached updateAvailable")
            return
        }
        #expect(cachedRelease.version == "0.3.0")

        // Skipping version suppresses notification
        let skippedProvider = GitHubReleaseUpdateProvider(config: config, httpClient: notModifiedClient, cacheStore: cache, skippedVersion: "0.3.0")
        #expect(await skippedProvider.checkForUpdates(currentVersion: "0.1.0") == .upToDate(currentVersion: "0.1.0"))
    }

    @Test("ReleaseVerifier checks SHA-256 and CryptoKit Ed25519 signatures")
    func sha256AndEd25519Verification() throws {
        let archive = Data("mock-release-archive-bytes".utf8)
        let hex = ReleaseVerifier.sha256Hex(of: archive)
        let checksums = "\(hex)  ClaudeCodeButler-0.3.0.zip\n"
        let parsed = ReleaseVerifier.parseChecksum(in: checksums, matchingFileName: "ClaudeCodeButler-0.3.0.zip")
        #expect(parsed == hex)
        try ReleaseVerifier.verifySHA256(archiveData: archive, expectedHex: parsed!)

        #expect(throws: ReleaseVerificationError.checksumMismatch) {
            try ReleaseVerifier.verifySHA256(archiveData: Data("tampered".utf8), expectedHex: parsed!)
        }

        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKeyBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
        let signature = try privateKey.signature(for: archive)
        try ReleaseVerifier.verifyEd25519(archiveData: archive, signatureData: signature, publicKeyBase64: publicKeyBase64)

        #expect(throws: ReleaseVerificationError.invalidSignature) {
            try ReleaseVerifier.verifyEd25519(archiveData: Data("tampered".utf8), signatureData: signature, publicKeyBase64: publicKeyBase64)
        }
    }
}
