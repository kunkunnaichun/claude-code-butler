import CryptoKit
import Foundation

public struct UpdateCacheRecord: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var etag: String?
    public var checkedAt: Date
    public var latestRelease: UpdateRelease?

    public init(
        schemaVersion: Int = DataSchema.currentVersion,
        etag: String? = nil,
        checkedAt: Date = .now,
        latestRelease: UpdateRelease? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.etag = etag
        self.checkedAt = checkedAt
        self.latestRelease = latestRelease
    }
}

public struct UpdateCacheStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public init(paths: StoragePaths = StoragePaths()) {
        self.init(fileURL: paths.updateCacheFileURL)
    }

    public func load() -> UpdateCacheRecord? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let record = try? decoder.decode(UpdateCacheRecord.self, from: data),
              record.schemaVersion == DataSchema.currentVersion else {
            return nil
        }
        return record
    }

    public func save(_ record: UpdateCacheRecord) throws {
        var copy = record
        copy.schemaVersion = DataSchema.currentVersion
        try AtomicFileWriter.writeJSON(copy, to: fileURL)
    }
}

public enum ReleaseVerificationError: Error, Sendable, Equatable {
    case checksumMismatch
    case invalidPublicKey
    case invalidSignature
    case missingChecksumEntry
}

/// Verifies downloaded release archives using SHA-256 and optional CryptoKit Ed25519 signatures.
public enum ReleaseVerifier {
    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func parseChecksum(in text: String, matchingFileName fileName: String) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let parts = rawLine.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 2 else { continue }
            let digest = parts[0].lowercased()
            let name = parts.last!.replacingOccurrences(of: "*", with: "")
            if digest.count == 64 && (name == fileName || name.hasSuffix("/" + fileName)) {
                return digest
            }
        }
        return nil
    }

    public static func verifySHA256(archiveData: Data, expectedHex: String) throws {
        let actual = sha256Hex(of: archiveData).lowercased()
        guard actual == expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            throw ReleaseVerificationError.checksumMismatch
        }
    }

    public static func verifyEd25519(
        archiveData: Data,
        signatureData: Data,
        publicKeyBase64: String
    ) throws {
        guard let keyData = Data(base64Encoded: publicKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
            throw ReleaseVerificationError.invalidPublicKey
        }
        guard publicKey.isValidSignature(signatureData, for: archiveData) else {
            throw ReleaseVerificationError.invalidSignature
        }
    }
}

/// GitHub Releases `UpdateProvider` with `ETag` caching (`304` avoids rate limits) and SemVer comparison.
public struct GitHubReleaseUpdateProvider: UpdateProvider {
    private struct GitHubAsset: Decodable {
        let name: String
        let browser_download_url: String
    }

    private struct GitHubReleasePayload: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let published_at: String?
        let html_url: String
        let assets: [GitHubAsset]?
    }

    public let config: UpdateConfig
    public let httpClient: any HTTPClient
    public let cacheStore: UpdateCacheStore
    public let skippedVersion: String?

    public init(
        config: UpdateConfig = AppConfig.current.update,
        httpClient: any HTTPClient = GitHubReleaseClient(),
        cacheStore: UpdateCacheStore = UpdateCacheStore(),
        skippedVersion: String? = nil
    ) {
        self.config = config
        self.httpClient = httpClient
        self.cacheStore = cacheStore
        self.skippedVersion = skippedVersion
    }

    public func checkForUpdates(currentVersion: String) async -> UpdateCheckOutcome {
        guard config.isConfigured,
              let repo = config.githubRepository?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            return .notConfigured
        }

        let cached = cacheStore.load()
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("ClaudeCodeButler/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        if let etag = cached?.etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        do {
            let response = try await httpClient.send(request)
            if response.statusCode == 304, let cachedRelease = cached?.latestRelease {
                try? cacheStore.save(UpdateCacheRecord(etag: cached?.etag, checkedAt: .now, latestRelease: cachedRelease))
                return evaluate(release: cachedRelease, currentVersion: currentVersion)
            }
            if response.statusCode == 404 {
                return .failed(message: L("无法访问发布页，请检查 GitHub CLI 登录和仓库权限", "Cannot access releases. Check GitHub CLI permissions."))
            }
            guard (200..<300).contains(response.statusCode) else {
                return .failed(message: L("检查更新失败（HTTP \(response.statusCode)）", "Update check failed (HTTP \(response.statusCode))."))
            }

            let payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: response.body)
            guard let release = makeRelease(from: payload) else {
                return .failed(message: L("无法解析最新版本信息", "Invalid release information."))
            }
            let newETag = response.headers["etag"]
            try? cacheStore.save(UpdateCacheRecord(etag: newETag, checkedAt: .now, latestRelease: release))
            return evaluate(release: release, currentVersion: currentVersion)
        } catch {
            return .failed(message: L("网络异常，暂时无法检查更新", "Network error. Check for updates later."))
        }
    }

    private func evaluate(release: UpdateRelease, currentVersion: String) -> UpdateCheckOutcome {
        if let skippedVersion, !skippedVersion.isEmpty,
           release.version == skippedVersion || release.tagName == skippedVersion {
            return .upToDate(currentVersion: currentVersion)
        }
        guard let current = SemanticVersion(parsing: currentVersion),
              let latest = SemanticVersion(parsing: release.tagName) else {
            return .upToDate(currentVersion: currentVersion)
        }
        if latest > current {
            return .updateAvailable(release)
        }
        return .upToDate(currentVersion: currentVersion)
    }

    private func makeRelease(from payload: GitHubReleasePayload) -> UpdateRelease? {
        guard let htmlURL = URL(string: payload.html_url) else { return nil }
        let version = SemanticVersion(parsing: payload.tag_name)?.description
            ?? payload.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let formatter = ISO8601DateFormatter()
        let publishedAt = payload.published_at.flatMap { formatter.date(from: $0) }
        let assets = payload.assets ?? []

        let archive = (assets.first {
            $0.name == "ClaudeCodeButler-\(version)-arm64.zip"
        } ?? assets.first {
            $0.name.lowercased().hasSuffix(".zip") || $0.name.lowercased().hasSuffix(".dmg")
        }).flatMap { URL(string: $0.browser_download_url) }

        let checksum = assets.first {
            let lower = $0.name.lowercased()
            return lower.contains("sha256") || lower.contains("checksum")
        }.flatMap { URL(string: $0.browser_download_url) }

        let signature = assets.first {
            $0.name.lowercased().hasSuffix(".sig")
        }.flatMap { URL(string: $0.browser_download_url) }

        return UpdateRelease(
            version: version,
            tagName: payload.tag_name,
            title: (payload.name?.isEmpty == false ? payload.name! : payload.tag_name),
            releaseNotes: (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            publishedAt: publishedAt,
            htmlURL: htmlURL,
            archiveURL: archive,
            checksumURL: checksum,
            signatureURL: signature
        )
    }
}
