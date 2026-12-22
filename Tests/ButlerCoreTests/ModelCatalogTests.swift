import Foundation
import Testing
@testable import ButlerCore

private struct StubCatalogHTTPClient: HTTPClient {
    let handler: @Sendable (URLRequest) async throws -> HTTPResponseData

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        try await handler(request)
    }
}

@Suite("ModelCatalog & Remote Sync")
struct ModelCatalogTests {
    @Test("Bundled catalog includes Opus 5.6 and Sonnet 5.6 at top of presets")
    func bundledCatalogIncludes56() throws {
        let catalog = try #require(ModelCatalog.loadBundled())
        let ids = Set(catalog.allModels.map(\.id))
        #expect(ids.contains("claude-opus-5-6"))
        #expect(ids.contains("claude-sonnet-5-6"))
        #expect(catalog.preferredProbeModels.first == "claude-opus-5-6")

        let opus = try #require(catalog.families.first { $0.id == "opus" })
        let sonnet = try #require(catalog.families.first { $0.id == "sonnet" })
        #expect(ModelCatalog.latestModel(in: opus)?.id == "claude-opus-5-6")
        #expect(ModelCatalog.latestModel(in: sonnet)?.id == "claude-sonnet-5-6")
    }

    @Test("Formats [1m] suffixes cleanly without doubling badges")
    func formatsContextSuffix() {
        #expect(ModelCatalog.has1MSuffix("sonnet[1m]"))
        #expect(ModelCatalog.has1MSuffix("claude-opus-5-6[1M]"))
        #expect(!ModelCatalog.has1MSuffix("claude-opus-5-6"))
        #expect(ModelCatalog.formatDisplayName("sonnet[1m]") == "Sonnet")
        #expect(ModelCatalog.formatDisplayName("claude-opus-5-6[1m]") == "Opus 5.6")
        #expect(ModelCatalog.formatDisplayName("claude-sonnet-5-6") == "Sonnet 5.6")
    }

    @Test("Merging discovered models auto-groups families and sorts newest-first")
    func mergesAndGroupsDiscoveredModels() throws {
        let base = try #require(ModelCatalog.loadBundled())
        let merged = base.merging(discoveredModels: [
            "claude-opus-5-7",
            "claude-sonnet-6",
            "claude-opus-5-6",
            "sonnet[1m]",
            "sonnet",
            "opus",
            "vendor-custom-model"
        ])

        let opus = try #require(merged.families.first { $0.id == "opus" })
        #expect(opus.models.first?.id == "claude-opus-5-7")
        #expect(opus.models.filter { $0.id == "claude-opus-5-6" }.count == 1)
        #expect(!opus.models.contains { $0.id.lowercased() == "opus" })

        let sonnet = try #require(merged.families.first { $0.id == "sonnet" })
        #expect(sonnet.models.first?.id == "claude-sonnet-6")
        #expect(!sonnet.models.contains { $0.id.lowercased() == "sonnet" })

        let custom = try #require(merged.families.first { $0.id == "custom" })
        #expect(custom.models.first?.id == "vendor-custom-model")
    }

    @Test("RemoteModelCatalogProvider caches 200 with ETag, honors 304, and ignores invalid/404")
    func remoteCatalogSyncLifecycle() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-catalog-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = StoragePaths(bundleIdentifier: "io.github.test.catalog", homeDirectory: root)
        try paths.ensureDirectories()

        let remoteCatalog = ModelCatalog(
            preferredProbeModels: ["claude-opus-5-7"],
            families: [ModelFamily(id: "opus", displayName: "Opus", models: [ModelEntry(id: "claude-opus-5-7", label: "Opus 5.7")])]
        )
        let remoteData = try JSONEncoder().encode(remoteCatalog)

        // 1. 200 OK caches catalog + ETag
        let p200 = RemoteModelCatalogProvider(
            repository: "example/repo",
            paths: paths,
            httpClient: StubCatalogHTTPClient { _ in
                HTTPResponseData(statusCode: 200, body: remoteData, headers: ["etag": "\"v1\""])
            },
            minIntervalSeconds: 0
        )
        let fetched = await p200.refresh(force: true)
        #expect(fetched == remoteCatalog)

        // 2. 304 Not Modified sends If-None-Match and keeps cache
        let p304 = RemoteModelCatalogProvider(
            repository: "example/repo",
            paths: paths,
            httpClient: StubCatalogHTTPClient { req in
                #expect(req.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"")
                return HTTPResponseData(statusCode: 304, body: Data())
            },
            minIntervalSeconds: 0
        )
        let kept = await p304.refresh(force: true)
        #expect(kept == remoteCatalog)

        // 3. Invalid payload leaves cached catalog intact and returns cached copy
        let pBad = RemoteModelCatalogProvider(
            repository: "example/repo",
            paths: paths,
            httpClient: StubCatalogHTTPClient { _ in
                HTTPResponseData(statusCode: 200, body: Data("not-json".utf8))
            },
            minIntervalSeconds: 0
        )
        let afterBad = await pBad.refresh(force: true)
        #expect(afterBad == remoteCatalog)
        #expect(ModelCatalog.loadEffective(cachedRemoteURL: paths.remoteModelCatalogCacheURL) == remoteCatalog)

        // 4. 404 (e.g. private repo) leaves cached catalog intact silently
        let p404 = RemoteModelCatalogProvider(
            repository: "example/repo",
            paths: paths,
            httpClient: StubCatalogHTTPClient { _ in
                HTTPResponseData(statusCode: 404, body: Data())
            },
            minIntervalSeconds: 0
        )
        let after404 = await p404.refresh(force: true)
        #expect(after404 == remoteCatalog)
    }
}
