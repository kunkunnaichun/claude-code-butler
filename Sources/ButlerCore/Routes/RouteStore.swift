import Foundation

public struct RouteMetadataOverride: Codable, Sendable, Equatable {
    public var name: String?
    public var topUpURL: String?

    public init(name: String? = nil, topUpURL: String? = nil) {
        self.name = name
        self.topUpURL = topUpURL
    }
}

/// Non-secret managed route record persisted in `Application Support/<bundleID>/routes.json`.
/// The API key / auth token itself lives in `SecretStore`, keyed by `id`.
public struct ManagedRouteRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var host: String
    public var baseURL: String
    public var topUpURL: String
    public var model: String
    public var favorite: Bool
    public var default1M: Bool
    public var createdAt: Date

    public init(
        id: String,
        name: String,
        host: String,
        baseURL: String,
        topUpURL: String,
        model: String = "",
        favorite: Bool = false,
        default1M: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.baseURL = baseURL
        self.topUpURL = topUpURL
        self.model = model
        self.favorite = favorite
        self.default1M = default1M
        self.createdAt = createdAt
    }
}

public struct RouteStoreDocument: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var managedRoutes: [ManagedRouteRecord]
    public var metadataOverrides: [String: RouteMetadataOverride]
    public var bans: [String: RouteBan]

    public init(
        schemaVersion: Int = DataSchema.currentVersion,
        managedRoutes: [ManagedRouteRecord] = [],
        metadataOverrides: [String: RouteMetadataOverride] = [:],
        bans: [String: RouteBan] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.managedRoutes = managedRoutes
        self.metadataOverrides = metadataOverrides
        self.bans = bans
    }
}

public struct HealthCacheDocument: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var checkedAt: Date
    public var results: [String: RouteHealth]

    public init(
        schemaVersion: Int = DataSchema.currentVersion,
        checkedAt: Date,
        results: [String: RouteHealth]
    ) {
        self.schemaVersion = schemaVersion
        self.checkedAt = checkedAt
        self.results = results
    }
}

public enum RouteStoreError: Error, Sendable, Equatable {
    case invalidEndpoint
    case missingSecret
}

/// Manages schema-versioned persistent route metadata (`Application Support`) and secrets (`SecretStore`).
public struct RouteStore: Sendable {
    public let routesFileURL: URL
    public let secretStore: any SecretStore

    public init(routesFileURL: URL, secretStore: any SecretStore) {
        self.routesFileURL = routesFileURL
        self.secretStore = secretStore
    }

    public init(paths: StoragePaths = StoragePaths(), secretStore: any SecretStore = KeychainSecretStore()) {
        self.init(routesFileURL: paths.routesFileURL, secretStore: secretStore)
    }

    public func loadDocument() -> RouteStoreDocument {
        guard let data = try? Data(contentsOf: routesFileURL) else {
            return RouteStoreDocument()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let doc = try? decoder.decode(RouteStoreDocument.self, from: data) else {
            return RouteStoreDocument()
        }
        return doc
    }

    public func saveDocument(_ document: RouteStoreDocument) throws {
        var normalized = document
        normalized.schemaVersion = DataSchema.currentVersion
        try AtomicFileWriter.writeJSON(normalized, to: routesFileURL)
    }

    @discardableResult
    public func upsertManagedRoute(
        baseURL: String,
        secret: String,
        name: String = "",
        topUpURL: String = "",
        model: String = "",
        favorite: Bool = false,
        default1M: Bool = false,
        now: Date = .now
    ) throws -> ManagedRouteRecord {
        let trimmedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSecret.isEmpty else {
            throw RouteStoreError.missingSecret
        }
        guard let normalized = URLNormalizer.normalize(baseURL) else {
            throw RouteStoreError.invalidEndpoint
        }

        let id = RouteID.make(host: normalized.host, secret: trimmedSecret)
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? URLNormalizer.defaultDisplayName(forHost: normalized.host)
            : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTopUp = topUpURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? normalized.topUpURL
            : topUpURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)

        try secretStore.setSecret(trimmedSecret, forAccount: id)

        var doc = loadDocument()
        let record = ManagedRouteRecord(
            id: id,
            name: resolvedName,
            host: normalized.host,
            baseURL: normalized.apiBase,
            topUpURL: resolvedTopUp,
            model: resolvedModel,
            favorite: favorite,
            default1M: default1M,
            createdAt: now
        )
        if let index = doc.managedRoutes.firstIndex(where: { $0.id == id }) {
            doc.managedRoutes[index] = record
        } else {
            doc.managedRoutes.append(record)
        }
        doc.metadataOverrides[id] = RouteMetadataOverride(name: resolvedName, topUpURL: resolvedTopUp)
        try saveDocument(doc)
        return record
    }

    public func deleteManagedRoute(id: String) throws {
        var doc = loadDocument()
        doc.managedRoutes.removeAll { $0.id == id }
        doc.metadataOverrides.removeValue(forKey: id)
        doc.bans.removeValue(forKey: id)
        try saveDocument(doc)
        try secretStore.deleteSecret(forAccount: id)
    }

    public func setBan(_ ban: RouteBan?) throws {
        guard let ban else { return }
        var doc = loadDocument()
        doc.bans[ban.routeID] = ban
        try saveDocument(doc)
    }

    public func clearBan(routeID: String) throws {
        var doc = loadDocument()
        doc.bans.removeValue(forKey: routeID)
        try saveDocument(doc)
    }

    public func setMetadataOverride(_ override: RouteMetadataOverride, forRouteID routeID: String) throws {
        var doc = loadDocument()
        doc.metadataOverrides[routeID] = override
        if let index = doc.managedRoutes.firstIndex(where: { $0.id == routeID }) {
            if let name = override.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                doc.managedRoutes[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let topUp = override.topUpURL, !topUp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                doc.managedRoutes[index].topUpURL = topUp.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        try saveDocument(doc)
    }
}

/// Disposable probe-health cache stored under `Caches/<bundleID>/route-health.json`.
public struct HealthCacheStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public init(paths: StoragePaths = StoragePaths()) {
        self.init(fileURL: paths.healthCacheFileURL)
    }

    public func load() -> HealthCacheDocument? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let doc = try? decoder.decode(HealthCacheDocument.self, from: data),
              doc.schemaVersion == DataSchema.currentVersion else {
            return nil
        }
        return doc
    }

    public func save(_ document: HealthCacheDocument) throws {
        var copy = document
        copy.schemaVersion = DataSchema.currentVersion
        try AtomicFileWriter.writeJSON(copy, to: fileURL)
    }
}
