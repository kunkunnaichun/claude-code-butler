import Foundation
import SQLite3

/// Discovers Claude Code routes cleanly with zero hardcoded personal names or aliases.
/// Sources (all optional):
/// 1. Managed routes stored in `RouteStore` (secrets resolved via `SecretStore`)
/// 2. Generic `alias <name>=...claude...--settings <file>` entries in `~/.zshrc`
/// 3. `~/.claude/settings.*.json`
/// 4. Optional read-only `~/.cc-switch/cc-switch.db` (`app_type = 'claude'`)
public struct RouteDiscovery: Sendable {
    public let homeDirectory: URL
    public let routeStore: RouteStore
    public let optionalCCSwitchDatabaseURL: URL?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        routeStore: RouteStore,
        optionalCCSwitchDatabaseURL: URL? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.routeStore = routeStore
        self.optionalCCSwitchDatabaseURL = optionalCCSwitchDatabaseURL
    }

    public init(paths: StoragePaths = StoragePaths(), secretStore: any SecretStore = KeychainSecretStore()) {
        self.homeDirectory = paths.claudeProjectsDirectory
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        self.routeStore = RouteStore(paths: paths, secretStore: secretStore)
        self.optionalCCSwitchDatabaseURL = paths.optionalCCSwitchDatabaseURL
    }

    public func loadRoutes(fileManager: FileManager = .default) -> [ResolvedRoute] {
        loadRoutes(document: routeStore.loadDocument(), fileManager: fileManager)
    }

    public func loadRoutes(document doc: RouteStoreDocument, fileManager: FileManager = .default) -> [ResolvedRoute] {
        var orderedIDs: [String] = []
        var byID: [String: ResolvedRoute] = [:]

        func merge(
            source: RouteSourceKind,
            suggestedTitle: String,
            credentials: RouteCredentials,
            favorite: Bool = false,
            default1M: Bool = false,
            explicitTopUpURL: String? = nil
        ) {
            let secret = credentials.primarySecret
            guard !secret.isEmpty,
                  let normalized = URLNormalizer.normalize(credentials.baseURL) else {
                return
            }

            let id = RouteID.make(host: normalized.host, secret: secret)
            if var existing = byID[id] {
                if !credentials.model.isEmpty && !existing.entry.models.contains(credentials.model) {
                    existing.entry.models.append(credentials.model)
                    if existing.entry.model.isEmpty {
                        existing.entry.model = credentials.model
                    }
                }
                if favorite { existing.entry.favorite = true }
                if default1M { existing.entry.default1M = true }
                if source == .managed { existing.entry.source = .managed }
                byID[id] = existing
                return
            }

            let override = doc.metadataOverrides[id]
            let overrideName = override?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let overrideTopUp = override?.topUpURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let displayName = !overrideName.isEmpty ? overrideName : suggestedTitle
            let topUp = !overrideTopUp.isEmpty
                ? overrideTopUp
                : (explicitTopUpURL?.isEmpty == false ? explicitTopUpURL! : normalized.topUpURL)

            var normalizedCreds = credentials
            normalizedCreds.baseURL = normalized.apiBase

            let entry = RouteEntry(
                id: id,
                name: displayName,
                host: normalized.host,
                baseURL: normalized.apiBase,
                topUpURL: topUp,
                model: credentials.model,
                models: credentials.model.isEmpty ? [] : [credentials.model],
                source: source,
                favorite: favorite,
                default1M: default1M
            )
            orderedIDs.append(id)
            byID[id] = ResolvedRoute(entry: entry, credentials: normalizedCreds)
        }

        // 1. Managed routes (preferred source of truth for user-added routes)
        for record in doc.managedRoutes {
            guard let secret = (try? routeStore.secretStore.secret(forAccount: record.id)) ?? nil,
                  !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            let creds = RouteCredentials(
                baseURL: record.baseURL,
                authToken: secret,
                model: record.model
            )
            merge(
                source: .managed,
                suggestedTitle: record.name,
                credentials: creds,
                favorite: record.favorite,
                default1M: record.default1M,
                explicitTopUpURL: record.topUpURL
            )
        }

        // 2. Generic shell aliases pointing to `claude --settings <file>`
        loadZshAliases(fileManager: fileManager, merge: merge)

        // 3. Existing ~/.claude/settings.*.json files (read-only)
        let claudeDir = homeDirectory.appendingPathComponent(".claude", isDirectory: true)
        if let files = try? fileManager.contentsOfDirectory(
            at: claudeDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            let matches = files
                .filter { $0.lastPathComponent.hasPrefix("settings.") && $0.pathExtension == "json" && $0.lastPathComponent != "settings.json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for file in matches {
                guard let creds = Self.readCredentials(fromSettingsFile: file),
                      let normalized = URLNormalizer.normalize(creds.baseURL) else {
                    continue
                }
                let slug = file.lastPathComponent
                    .replacingOccurrences(of: "settings.", with: "")
                    .replacingOccurrences(of: ".json", with: "")
                let title = slug.isEmpty
                    ? URLNormalizer.defaultDisplayName(forHost: normalized.host)
                    : URLNormalizer.defaultDisplayName(forHost: normalized.host, note: slug)
                merge(source: .settingsFile, suggestedTitle: title, credentials: creds)
            }
        }

        // 4. Optional read-only ~/.cc-switch/cc-switch.db importer
        if let dbURL = optionalCCSwitchDatabaseURL, fileManager.isReadableFile(atPath: dbURL.path) {
            for (name, rawConfig) in Self.readCCSwitchProviders(from: dbURL) {
                guard let data = rawConfig.data(using: .utf8),
                      let creds = Self.readCredentials(fromSettingsData: data),
                      let normalized = URLNormalizer.normalize(creds.baseURL) else {
                    continue
                }
                let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = trimmedName.isEmpty
                    ? URLNormalizer.defaultDisplayName(forHost: normalized.host)
                    : trimmedName
                merge(source: .ccSwitch, suggestedTitle: title, credentials: creds)
            }
        }

        return orderedIDs.compactMap { byID[$0] }
    }

    private func loadZshAliases(
        fileManager: FileManager,
        merge: (RouteSourceKind, String, RouteCredentials, Bool, Bool, String?) -> Void
    ) {
        let zshrc = homeDirectory.appendingPathComponent(".zshrc", isDirectory: false)
        guard let text = try? String(contentsOf: zshrc, encoding: .utf8) else { return }

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("alias "),
                  let eqIdx = line.firstIndex(of: "=") else { continue }
            let aliasName = String(line[line.index(line.startIndex, offsetBy: 6)..<eqIdx])
                .trimmingCharacters(in: .whitespaces)
            let rhs = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            let command = Self.unquoteShellToken(rhs)
            guard command.contains("claude"), command.contains("--settings") else { continue }

            let tokens = Self.splitShellTokens(command)
            guard let flagIdx = tokens.firstIndex(of: "--settings"),
                  flagIdx + 1 < tokens.count else { continue }

            let rawPath = tokens[flagIdx + 1]
            let expandedPath = rawPath.hasPrefix("~/")
                ? homeDirectory.appendingPathComponent(String(rawPath.dropFirst(2))).path
                : (rawPath as NSString).expandingTildeInPath
            let fileURL = URL(fileURLWithPath: expandedPath)
            guard fileManager.isReadableFile(atPath: fileURL.path),
                  let creds = Self.readCredentials(fromSettingsFile: fileURL),
                  let normalized = URLNormalizer.normalize(creds.baseURL) else {
                continue
            }

            let has1M = tokens.contains("context-1m-2025-08-07")
            let title = aliasName.isEmpty
                ? URLNormalizer.defaultDisplayName(forHost: normalized.host)
                : URLNormalizer.defaultDisplayName(forHost: normalized.host, note: aliasName)
            merge(.alias, title, creds, true, has1M, nil)
        }
    }

    public static func readCredentials(fromSettingsFile url: URL) -> RouteCredentials? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return readCredentials(fromSettingsData: data)
    }

    public static func readCredentials(fromSettingsData data: Data) -> RouteCredentials? {
        guard let root = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
            return nil
        }
        let envObject = root["env"]?.objectValue ?? [:]
        var envStrings: [String: String] = [:]
        for (key, value) in envObject {
            if let str = value.stringValue {
                envStrings[key] = str
            }
        }
        let baseURL = envStrings["ANTHROPIC_BASE_URL"] ?? ""
        let apiKey = envStrings["ANTHROPIC_API_KEY"] ?? ""
        let authToken = envStrings["ANTHROPIC_AUTH_TOKEN"] ?? ""
        let model = envStrings["ANTHROPIC_MODEL"] ?? root["model"]?.stringValue ?? ""
        guard !baseURL.isEmpty, !(apiKey.isEmpty && authToken.isEmpty) else {
            return nil
        }
        return RouteCredentials(
            baseURL: baseURL,
            apiKey: apiKey,
            authToken: authToken,
            model: model,
            extraEnv: envStrings,
            rawSettings: root
        )
    }

    /// Optional read-only SQLite importer for users migrating from cc-switch.
    static func readCCSwitchProviders(from dbURL: URL) -> [(name: String, settingsJSON: String)] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 2000)

        let sql = "SELECT name, settings_config FROM providers WHERE app_type = ? ORDER BY sort_index, name"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        let appType = "claude"
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, appType, -1, transient)

        var results: [(String, String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let name = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let raw = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "{}"
            results.append((name, raw))
        }
        return results
    }

    private static func unquoteShellToken(_ text: String) -> String {
        guard text.count >= 2 else { return text }
        if (text.hasPrefix("'") && text.hasSuffix("'")) || (text.hasPrefix("\"") && text.hasSuffix("\"")) {
            return String(text.dropFirst().dropLast())
        }
        return text
    }

    static func splitShellTokens(_ command: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var escaping = false

        for ch in command {
            if escaping {
                current.append(ch)
                escaping = false
                continue
            }
            if ch == "\\" && quote != "'" {
                escaping = true
                continue
            }
            if let active = quote {
                if ch == active {
                    quote = nil
                } else {
                    current.append(ch)
                }
                continue
            }
            if ch == "'" || ch == "\"" {
                quote = ch
                continue
            }
            if ch.isWhitespace {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }
}
