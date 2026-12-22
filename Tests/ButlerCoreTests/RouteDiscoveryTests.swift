import Foundation
import SQLite3
import Testing
@testable import ButlerCore

@Suite("M2 Route Discovery")
struct RouteDiscoveryTests {
    @Test("Zero-config home directory returns empty routes cleanly")
    func emptyHomeReturnsEmpty() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-empty-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = StoragePaths(bundleIdentifier: "io.github.test.butler", homeDirectory: root)
        let discovery = RouteDiscovery(paths: paths, secretStore: InMemorySecretStore())
        #expect(discovery.loadRoutes().isEmpty)
    }

    @Test("Discovers and deduplicates managed, zsh alias, settings file, and read-only cc-switch SQLite routes")
    func discoversAndDeduplicatesSources() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-disc-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let fm = FileManager.default
        let claudeDir = root.appendingPathComponent(".claude", isDirectory: true)
        let switchDir = root.appendingPathComponent(".cc-switch", isDirectory: true)
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: switchDir, withIntermediateDirectories: true)

        // Settings file 1 (also referenced by a zsh alias with 1M beta)
        let settings1 = """
        {"env":{"ANTHROPIC_BASE_URL":"https://api.alpha.example","ANTHROPIC_AUTH_TOKEN":"sk-alpha-111111111111","ANTHROPIC_MODEL":"claude-sonnet-5"}}
        """
        let settings1URL = claudeDir.appendingPathComponent("settings.alpha.json")
        try settings1.write(to: settings1URL, atomically: true, encoding: .utf8)

        let zshrc = "alias cc-alpha='claude --settings ~/.claude/settings.alpha.json --betas context-1m-2025-08-07'\n"
        try zshrc.write(to: root.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)

        // cc-switch SQLite DB containing one duplicate (alpha) and one unique (beta)
        let dbURL = switchDir.appendingPathComponent("cc-switch.db")
        try createCCSwitchDB(at: dbURL, rows: [
            (
                "Alpha Dup",
                #"{"env":{"ANTHROPIC_BASE_URL":"https://api.alpha.example","ANTHROPIC_AUTH_TOKEN":"sk-alpha-111111111111","ANTHROPIC_MODEL":"claude-opus-5"}}"#
            ),
            (
                "Beta Switch",
                #"{"env":{"ANTHROPIC_BASE_URL":"https://api.beta.example","ANTHROPIC_API_KEY":"sk-beta-222222222222"}}"#
            )
        ])

        let secrets = InMemorySecretStore()
        let paths = StoragePaths(bundleIdentifier: "io.github.test.butler", homeDirectory: root)
        let store = RouteStore(paths: paths, secretStore: secrets)
        try store.upsertManagedRoute(
            baseURL: "https://api.gamma.example",
            secret: "sk-gamma-333333333333",
            name: "Gamma Managed"
        )

        let discovery = RouteDiscovery(paths: paths, secretStore: secrets)
        let routes = discovery.loadRoutes()
        #expect(routes.count == 3)

        let gamma = routes.first(where: { $0.entry.host == "api.gamma.example" })
        #expect(gamma?.entry.source == .managed)
        #expect(gamma?.entry.name == "Gamma Managed")

        let alpha = routes.first(where: { $0.entry.host == "api.alpha.example" })
        #expect(alpha?.entry.source == .alias)
        #expect(alpha?.entry.favorite == true)
        #expect(alpha?.entry.default1M == true)
        #expect(alpha?.entry.models.contains("claude-sonnet-5") == true)
        #expect(alpha?.entry.models.contains("claude-opus-5") == true)

        let beta = routes.first(where: { $0.entry.host == "api.beta.example" })
        #expect(beta?.entry.source == .ccSwitch)
        #expect(beta?.entry.name == "Beta Switch")
    }

    private func createCCSwitchDB(at url: URL, rows: [(String, String)]) throws {
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        guard let db else { return }
        defer { sqlite3_close(db) }

        let createSQL = """
        CREATE TABLE providers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            app_type TEXT NOT NULL,
            name TEXT NOT NULL,
            settings_config TEXT NOT NULL,
            sort_index INTEGER DEFAULT 0
        );
        """
        #expect(sqlite3_exec(db, createSQL, nil, nil, nil) == SQLITE_OK)

        let insertSQL = "INSERT INTO providers (app_type, name, settings_config, sort_index) VALUES ('claude', ?, ?, ?);"
        var stmt: OpaquePointer?
        #expect(sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK)
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

        for (index, row) in rows.enumerated() {
            sqlite3_reset(stmt)
            sqlite3_bind_text(stmt, 1, row.0, -1, transient)
            sqlite3_bind_text(stmt, 2, row.1, -1, transient)
            sqlite3_bind_int(stmt, 3, Int32(index))
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
        }
    }
}
