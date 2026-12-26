import CryptoKit
import Foundation

public enum RouteSourceKind: String, Codable, Sendable, Equatable {
    case managed
    case alias
    case settingsFile
    case ccSwitch
}

public enum RouteProbeKind: String, Codable, Sendable, Equatable {
    case ok
    case cliOnly = "cli_only"
    case routeDead = "route_dead"
    case rateLimit = "rate_limit"
    case modelError = "model_err"
    case networkError = "net_err"
}

public struct RouteHealth: Codable, Sendable, Equatable {
    public var name: String
    public var host: String
    public var ok: Bool
    public var reason: String
    public var supportedModels: [String]
    public var modelErrors: [String: String]
    public var supports1M: Bool
    public var reason1M: String
    public var check: RouteCheck?

    public init(
        name: String,
        host: String,
        ok: Bool,
        reason: String,
        supportedModels: [String] = [],
        modelErrors: [String: String] = [:],
        supports1M: Bool = true,
        reason1M: String = ""
    ) {
        self.name = name
        self.host = host
        self.ok = ok
        self.reason = reason
        self.supportedModels = supportedModels
        self.modelErrors = modelErrors
        self.supports1M = supports1M
        self.reason1M = reason1M
    }
}

public struct RouteBan: Codable, Sendable, Equatable {
    public var routeID: String
    public var reason: String
    public var bannedAt: Date

    public init(routeID: String, reason: String = "", bannedAt: Date = .now) {
        self.routeID = routeID
        self.reason = reason
        self.bannedAt = bannedAt
    }
}

/// Most recent model list request. No latency is reported without an HTTP response.
public struct RouteCheck: Codable, Sendable, Equatable {
    public let date: Date
    public let milliseconds: Int?
    public let reason: String
}

/// Public route metadata safe to persist in JSON (never contains raw API keys).
public struct RouteEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var host: String
    public var baseURL: String
    public var topUpURL: String
    public var model: String
    public var models: [String]
    public var source: RouteSourceKind
    public var favorite: Bool
    public var default1M: Bool

    public var supportedModels: [String]
    public var modelErrors: [String: String]
    public var supports1M: Bool
    public var reason1M: String
    public var check: RouteCheck?

    public init(
        id: String,
        name: String,
        host: String,
        baseURL: String,
        topUpURL: String,
        model: String = "",
        models: [String] = [],
        source: RouteSourceKind,
        favorite: Bool = false,
        default1M: Bool = false,
        supportedModels: [String] = [],
        modelErrors: [String: String] = [:],
        supports1M: Bool = true,
        reason1M: String = ""
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.baseURL = baseURL
        self.topUpURL = topUpURL
        self.model = model
        self.models = models.isEmpty && !model.isEmpty ? [model] : models
        self.source = source
        self.favorite = favorite
        self.default1M = default1M
        self.supportedModels = supportedModels
        self.modelErrors = modelErrors
        self.supports1M = supports1M
        self.reason1M = reason1M
    }

    public func applying(health: RouteHealth) -> RouteEntry {
        var copy = self
        copy.supportedModels = health.supportedModels
        copy.modelErrors = health.modelErrors
        copy.supports1M = health.supports1M
        copy.reason1M = health.reason1M
        copy.check = health.check
        return copy
    }
}

/// Runtime route credentials resolved in memory from discovery sources or `SecretStore`.
public struct RouteCredentials: Sendable, Equatable {
    public var baseURL: String
    public var apiKey: String
    public var authToken: String
    public var model: String
    public var extraEnv: [String: String]
    public var rawSettings: [String: JSONValue]

    public var primarySecret: String {
        let trimmedAPIKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAPIKey.isEmpty { return trimmedAPIKey }
        return authToken.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public init(
        baseURL: String,
        apiKey: String = "",
        authToken: String = "",
        model: String = "",
        extraEnv: [String: String] = [:],
        rawSettings: [String: JSONValue] = [:]
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.authToken = authToken
        self.model = model
        self.extraEnv = extraEnv
        self.rawSettings = rawSettings
    }
}

public struct ResolvedRoute: Sendable, Equatable, Identifiable {
    public var entry: RouteEntry
    public var credentials: RouteCredentials
    public var id: String { entry.id }

    public init(entry: RouteEntry, credentials: RouteCredentials) {
        self.entry = entry
        self.credentials = credentials
    }
}

public struct RemovedRoute: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let host: String
    public let reason: String

    public var check: RouteCheck?

    public init(id: String, name: String, host: String, reason: String, check: RouteCheck? = nil) {
        self.check = check
        self.id = id
        self.name = name
        self.host = host
        self.reason = reason
    }
}

public struct VerificationReport: Codable, Sendable, Equatable {
    public let routes: [RouteEntry]
    public let removed: [RemovedRoute]
    public let total: Int
    public let checkedAt: Date
    public let isOffline: Bool

    public init(
        routes: [RouteEntry],
        removed: [RemovedRoute],
        total: Int,
        checkedAt: Date,
        isOffline: Bool
    ) {
        self.routes = routes
        self.removed = removed
        self.total = total
        self.checkedAt = checkedAt
        self.isOffline = isOffline
    }
}

/// Lightweight Sendable JSON value used to preserve unknown fields in Claude settings JSON.
public enum JSONValue: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }
}

public enum RouteID {
    public static func make(host: String, secret: String) -> String {
        let normalizedHost = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let payload = Data("\(normalizedHost)\0\(secret)".utf8)
        let digest = SHA256.hash(data: payload)
        let hex = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        return "provider:\(hex)"
    }
}

public enum SecretMasker {
    public static func mask(_ secret: String) -> String {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.count <= 12 {
            guard trimmed.count > 5 else { return "***" }
            return "\(trimmed.prefix(3))...\(trimmed.suffix(2))"
        }
        return "\(trimmed.prefix(7))...\(trimmed.suffix(4))"
    }
}

public struct NormalizedEndpoint: Sendable, Equatable {
    public let apiBase: String
    public let topUpURL: String
    public let host: String

    public init(apiBase: String, topUpURL: String, host: String) {
        self.apiBase = apiBase
        self.topUpURL = topUpURL
        self.host = host
    }
}

public enum URLNormalizer {
    private static let trailingSuffixRegex = try! NSRegularExpression(
        pattern: #"/(v1/models|v1/messages|v1/chat/completions|v1/responses|models|keys|dashboard|console|login|pricing)/?$"#,
        options: [.caseInsensitive]
    )

    public static func normalize(_ rawURL: String) -> NormalizedEndpoint? {
        var trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = trimmed.last, ".,;\"'".contains(last) {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            let isLocal = lower.hasPrefix("localhost")
                || lower.hasPrefix("127.0.0.1")
                || lower.hasPrefix("0.0.0.0")
            trimmed = (isLocal ? "http://" : "https://") + trimmed
        }

        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }

        let netloc = components.port.map { "\(host):\($0)" } ?? host
        let rawPath = components.path
        let strippedPath = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
        let range = NSRange(strippedPath.startIndex..., in: strippedPath)
        let cleanPath = trailingSuffixRegex.stringByReplacingMatches(
            in: strippedPath,
            options: [],
            range: range,
            withTemplate: ""
        )

        var apiBase = "\(scheme)://\(netloc)\(cleanPath)"
        while apiBase.hasSuffix("/") {
            apiBase.removeLast()
        }

        let topUp: String
        if rawPath.lowercased().contains("/keys") {
            topUp = trimmed
        } else {
            topUp = "\(scheme)://\(netloc)"
        }
        return NormalizedEndpoint(apiBase: apiBase, topUpURL: topUp, host: host)
    }

    public static func defaultDisplayName(forHost host: String, note: String = "") -> String {
        let lower = host.lowercased()
        let parts = lower.split(separator: ".").map(String.init)
        let rawLabel: String
        if (lower.hasPrefix("api.") || lower.hasPrefix("cn.")) && parts.count >= 3 {
            rawLabel = parts[1]
        } else if let first = parts.first {
            rawLabel = first
        } else {
            rawLabel = host
        }
        let pretty = rawLabel.prefix(1).uppercased() + rawLabel.dropFirst()
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedNote.isEmpty ? pretty : "\(pretty) · \(trimmedNote)"
    }
}

/// Writes JSON atomically with restrictive `0600` POSIX permissions.
enum AtomicFileWriter {
    static func writeJSON<T: Encodable>(_ value: T, to url: URL, fileManager: FileManager = .default) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        try writeData(data, to: url, fileManager: fileManager)
    }

    static func writeData(_ data: Data, to url: URL, fileManager: FileManager = .default) throws {
        let directory = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let tempURL = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        guard fileManager.createFile(
            atPath: tempURL.path,
            contents: nil,
            attributes: [.posixPermissions: NSNumber(value: Int16(0o600))]
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }

        do {
            let handle = try FileHandle(forWritingTo: tempURL)
            try handle.write(contentsOf: data)
            try handle.close()
            _ = try? fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o600))], ofItemAtPath: tempURL.path)
            if fileManager.fileExists(atPath: url.path) {
                _ = try fileManager.replaceItemAt(url, withItemAt: tempURL)
            } else {
                try fileManager.moveItem(at: tempURL, to: url)
            }
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw error
        }
    }
}
