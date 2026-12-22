import Foundation
import Testing
@testable import ButlerCore

@Suite("M2 Route Models and Store")
struct RouteModelsAndStoreTests {
    @Test("URLNormalizer strips known API and console suffixes")
    func urlNormalization() {
        let ep1 = URLNormalizer.normalize("https://api.example.com/v1/messages")
        #expect(ep1?.apiBase == "https://api.example.com")
        #expect(ep1?.host == "api.example.com")
        #expect(ep1?.topUpURL == "https://api.example.com")

        let ep2 = URLNormalizer.normalize("localhost:8080/v1/models")
        #expect(ep2?.apiBase == "http://localhost:8080")
        #expect(ep2?.host == "localhost")

        let ep3 = URLNormalizer.normalize("relay.example.dev/keys")
        #expect(ep3?.apiBase == "https://relay.example.dev")
        #expect(ep3?.topUpURL == "https://relay.example.dev/keys")

        #expect(URLNormalizer.normalize("   ") == nil)
    }

    @Test("RouteID is deterministic and SecretMasker hides secret middle")
    func idAndMasking() {
        let id1 = RouteID.make(host: "API.Example.COM", secret: "sk-test-1234567890abcd")
        let id2 = RouteID.make(host: "api.example.com", secret: "sk-test-1234567890abcd")
        let id3 = RouteID.make(host: "api.example.com", secret: "sk-test-different-value")
        #expect(id1 == id2)
        #expect(id1 != id3)
        #expect(id1.hasPrefix("provider:"))

        #expect(SecretMasker.mask("sk-1234567890abcdef") == "sk-1234...cdef")
        #expect(SecretMasker.mask("abcde") == "***")
    }

    @Test("RouteStore keeps secrets in SecretStore and never writes plaintext keys to routes.json")
    func storeSeparatesSecrets() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let secrets = InMemorySecretStore()
        let paths = StoragePaths(bundleIdentifier: "io.github.test.butler", homeDirectory: root)
        let store = RouteStore(paths: paths, secretStore: secrets)
        let sampleSecret = "sk-super-secret-value-987654"

        let record = try store.upsertManagedRoute(
            baseURL: "https://api.example.com/v1/messages",
            secret: sampleSecret,
            name: "Example Relay",
            model: "claude-sonnet-5"
        )

        #expect(try secrets.secret(forAccount: record.id) == sampleSecret)
        let rawJSON = try String(contentsOf: paths.routesFileURL, encoding: .utf8)
        #expect(!rawJSON.contains(sampleSecret))
        #expect(rawJSON.contains("\"schemaVersion\" : 1"))

        let doc = store.loadDocument()
        #expect(doc.schemaVersion == DataSchema.currentVersion)
        #expect(doc.managedRoutes.count == 1)
        #expect(doc.managedRoutes[0].baseURL == "https://api.example.com")

        try store.setBan(RouteBan(routeID: record.id, reason: "余额不足"))
        #expect(store.loadDocument().bans[record.id]?.reason == "余额不足")
        try store.clearBan(routeID: record.id)
        #expect(store.loadDocument().bans[record.id] == nil)

        try store.deleteManagedRoute(id: record.id)
        #expect(store.loadDocument().managedRoutes.isEmpty)
        #expect(try secrets.secret(forAccount: record.id) == nil)
    }

    @Test("HealthCacheStore persists and validates schemaVersion")
    func healthCacheRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = StoragePaths(bundleIdentifier: "io.github.test.butler", homeDirectory: root)
        let cache = HealthCacheStore(paths: paths)
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        try cache.save(HealthCacheDocument(
            checkedAt: now,
            results: ["provider:abc": RouteHealth(name: "Test", host: "example.com", ok: true, reason: "可用", supportedModels: ["claude-sonnet-5"], supports1M: true)]
        ))

        let loaded = cache.load()
        #expect(loaded?.schemaVersion == DataSchema.currentVersion)
        #expect(loaded?.results["provider:abc"]?.ok == true)
        #expect(loaded?.results["provider:abc"]?.supportedModels == ["claude-sonnet-5"])
    }
}
