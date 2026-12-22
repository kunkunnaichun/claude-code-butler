import Foundation

public struct RemoteCatalogMeta: Codable, Sendable, Equatable {
    public var etag: String?
    public var lastCheckedAt: TimeInterval?

    public init(etag: String? = nil, lastCheckedAt: TimeInterval? = nil) {
        self.etag = etag
        self.lastCheckedAt = lastCheckedAt
    }
}

/// Fetches the latest curated `default-models.json` from GitHub with ETag/304 caching.
/// Fails silently on private repos, offline states, or malformed payloads so bundled defaults always work.
public struct RemoteModelCatalogProvider: Sendable {
    public let repository: String?
    public let paths: StoragePaths
    public let httpClient: any HTTPClient
    public let minIntervalSeconds: TimeInterval

    public init(
        repository: String?,
        paths: StoragePaths,
        httpClient: any HTTPClient = URLSessionHTTPClient(),
        minIntervalSeconds: TimeInterval = 3600
    ) {
        self.repository = repository
        self.paths = paths
        self.httpClient = httpClient
        self.minIntervalSeconds = minIntervalSeconds
    }

    public var rawCatalogURL: URL? {
        guard let repo = repository?.trimmingCharacters(in: .whitespacesAndNewlines),
              repo.split(separator: "/").count == 2 else {
            return nil
        }
        return URL(string: "https://raw.githubusercontent.com/\(repo)/main/Sources/ButlerCore/Resources/default-models.json")
    }

    @discardableResult
    public func refresh(force: Bool = false, now: Date = Date()) async -> ModelCatalog? {
        guard let url = rawCatalogURL else { return nil }
        let meta = loadMeta()
        if !force, let last = meta.lastCheckedAt, now.timeIntervalSince1970 - last < minIntervalSeconds {
            return loadCached()
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("ClaudeCodeButler/1.0", forHTTPHeaderField: "User-Agent")
        if let etag = meta.etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        guard let response = try? await httpClient.send(request) else {
            return loadCached()
        }

        var updatedMeta = meta
        updatedMeta.lastCheckedAt = now.timeIntervalSince1970

        if response.statusCode == 304 {
            saveMeta(updatedMeta)
            return loadCached()
        }

        guard (200...299).contains(response.statusCode),
              let decoded = try? JSONDecoder().decode(ModelCatalog.self, from: response.body),
              decoded.isValid else {
            saveMeta(updatedMeta)
            return loadCached()
        }

        try? AtomicFileWriter.writeData(response.body, to: paths.remoteModelCatalogCacheURL)
        if let newETag = response.headers["etag"], !newETag.isEmpty {
            updatedMeta.etag = newETag
        }
        saveMeta(updatedMeta)
        return decoded
    }

    private func loadCached() -> ModelCatalog? {
        guard let catalog = try? ModelCatalog.load(from: paths.remoteModelCatalogCacheURL),
              catalog.isValid else {
            return nil
        }
        return catalog
    }

    private func loadMeta() -> RemoteCatalogMeta {
        guard let data = try? Data(contentsOf: paths.remoteModelCatalogMetaURL),
              let decoded = try? JSONDecoder().decode(RemoteCatalogMeta.self, from: data) else {
            return RemoteCatalogMeta()
        }
        return decoded
    }

    private func saveMeta(_ meta: RemoteCatalogMeta) {
        try? AtomicFileWriter.writeJSON(meta, to: paths.remoteModelCatalogMetaURL)
    }
}
