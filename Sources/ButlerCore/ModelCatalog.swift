import Foundation

public struct ModelEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

public struct ModelFamily: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let models: [ModelEntry]

    public init(id: String, displayName: String, models: [ModelEntry]) {
        self.id = id
        self.displayName = displayName
        self.models = models
    }
}

/// Single data-driven model catalog shared by UI pickers and route probing.
public struct ModelCatalog: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let preferredProbeModels: [String]
    public let families: [ModelFamily]

    public init(
        schemaVersion: Int = DataSchema.currentVersion,
        preferredProbeModels: [String],
        families: [ModelFamily]
    ) {
        self.schemaVersion = schemaVersion
        self.preferredProbeModels = preferredProbeModels
        self.families = families
    }

    public var allModels: [ModelEntry] {
        families.flatMap(\.models)
    }

    public var isValid: Bool {
        schemaVersion <= DataSchema.currentVersion
            && !families.isEmpty
            && allModels.allSatisfy { !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public static func load(from url: URL) throws -> ModelCatalog {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(ModelCatalog.self, from: data)
    }

    /// Resolves user override first, then validated cached remote catalog, then bundled resource.
    public static func loadEffective(
        overrideURL: URL? = nil,
        cachedRemoteURL: URL? = nil,
        fileManager: FileManager = .default
    ) -> ModelCatalog? {
        if let overrideURL, fileManager.isReadableFile(atPath: overrideURL.path),
           let overrideCatalog = try? load(from: overrideURL),
           overrideCatalog.isValid {
            return overrideCatalog
        }
        if let cachedRemoteURL, fileManager.isReadableFile(atPath: cachedRemoteURL.path),
           let cachedCatalog = try? load(from: cachedRemoteURL),
           cachedCatalog.isValid {
            return cachedCatalog
        }
        return loadBundled()
    }

    /// Safe lookup that works both in `swift test` and inside a packaged `.app` bundle.
    public static func loadBundled() -> ModelCatalog? {
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("default-models.json"),
            Bundle.main.resourceURL?.appendingPathComponent("ButlerCore_ButlerCore.bundle/default-models.json"),
            Bundle.main.bundleURL.appendingPathComponent("ButlerCore_ButlerCore.bundle/default-models.json"),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("ButlerCore_ButlerCore.bundle/default-models.json")
        ]

        for candidate in candidates.compactMap({ $0 }) {
            if let catalog = try? load(from: candidate) {
                return catalog
            }
        }

        if let url = Bundle.module.url(forResource: "default-models", withExtension: "json") {
            return try? load(from: url)
        }
        return nil
    }

    /// Returns whether a raw model identifier requests the 1M context suffix (e.g., `sonnet[1m]`).
    public static func has1MSuffix(_ raw: String) -> Bool {
        raw.localizedCaseInsensitiveContains("[1m]")
    }

    /// Removes trailing context qualifiers like `[1m]` so labels stay crisp and never duplicate `· 1M`.
    public static func strippingContextSuffix(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let pattern = #"\s*\[1m\]\s*$"#
        if let range = trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
            return String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    /// Infers the logical family key (`opus`, `sonnet`, `fable`, `haiku`, or `custom`) from a model ID.
    public static func inferredFamily(for raw: String) -> String {
        let normalized = strippingContextSuffix(raw).lowercased()
        if normalized.contains("opus") { return "opus" }
        if normalized.contains("sonnet") { return "sonnet" }
        if normalized.contains("fable") { return "fable" }
        if normalized.contains("haiku") { return "haiku" }
        return "custom"
    }

    /// Extracts numeric version components (`claude-opus-5-6` -> `[5, 6]`) for descending version sorts.
    public static func modelVersionKey(_ raw: String) -> [Int] {
        let clean = strippingContextSuffix(raw).lowercased()
        let withoutPrefix = clean.hasPrefix("claude-") ? String(clean.dropFirst(7)) : clean
        var numbers: [Int] = []
        for token in withoutPrefix.split(separator: "-") {
            if token.allSatisfy(\.isNumber), let val = Int(token) {
                // Skip 8-digit date stamps like 20250514 when comparing major/minor versions.
                if token.count >= 8 { continue }
                numbers.append(val)
            }
        }
        return numbers
    }

    /// Returns `true` when `lhs` represents a newer version than `rhs`.
    public static func isNewerModel(_ lhs: String, than rhs: String) -> Bool {
        let a = modelVersionKey(lhs)
        let b = modelVersionKey(rhs)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return lhs > rhs
    }

    /// Returns the newest model entry within a family (or `nil` if empty).
    public static func latestModel(in family: ModelFamily) -> ModelEntry? {
        family.models.sorted { isNewerModel($0.id, than: $1.id) }.first
    }

    /// Auto-groups newly discovered `/v1/models` IDs into known families and sorts each family newest-first.
    public func merging(discoveredModels: [String]) -> ModelCatalog {
        var seen = Set<String>()
        var buckets: [String: [ModelEntry]] = [:]
        var familyMeta: [(id: String, displayName: String)] = []

        for family in families {
            familyMeta.append((family.id, family.displayName))
            var list: [ModelEntry] = []
            for entry in family.models {
                let cleanID = Self.strippingContextSuffix(entry.id)
                guard !cleanID.isEmpty, seen.insert(cleanID).inserted else { continue }
                list.append(ModelEntry(id: cleanID, label: Self.formatDisplayName(cleanID)))
            }
            buckets[family.id] = list
        }

        let displayNames: [String: String] = [
            "opus": "Opus",
            "sonnet": "Sonnet",
            "fable": "Fable",
            "haiku": "Haiku",
            "custom": L("其他", "Other")
        ]

        let bareAliases: Set<String> = ["opus", "sonnet", "fable", "haiku", "default", "auto"]
        for raw in discoveredModels {
            let cleanID = Self.strippingContextSuffix(raw)
            let lowered = cleanID.lowercased()
            // Skip unversioned family shorthands (e.g. `sonnet[1m]` -> `sonnet`, `opus`) so the picker
            // never renders empty versionless rows alongside concrete model IDs.
            guard !cleanID.isEmpty,
                  !bareAliases.contains(lowered),
                  seen.insert(cleanID).inserted else { continue }
            let fam = Self.inferredFamily(for: cleanID)
            if buckets[fam] == nil {
                buckets[fam] = []
                familyMeta.append((fam, displayNames[fam] ?? fam.prefix(1).uppercased() + fam.dropFirst()))
            }
            buckets[fam, default: []].append(ModelEntry(id: cleanID, label: Self.formatDisplayName(cleanID)))
        }

        let mergedFamilies: [ModelFamily] = familyMeta.compactMap { meta in
            guard let entries = buckets[meta.id], !entries.isEmpty else { return nil }
            let sorted = entries.sorted { Self.isNewerModel($0.id, than: $1.id) }
            return ModelFamily(id: meta.id, displayName: meta.displayName, models: sorted)
        }

        return ModelCatalog(
            schemaVersion: schemaVersion,
            preferredProbeModels: preferredProbeModels,
            families: mergedFamilies
        )
    }

    public static func formatDisplayName(_ raw: String) -> String {
        let trimmed = strippingContextSuffix(raw)
        guard !trimmed.isEmpty else { return "" }
        let withoutPrefix = trimmed.hasPrefix("claude-") ? String(trimmed.dropFirst(7)) : trimmed
        let parts = withoutPrefix.split(separator: "-")
        guard !parts.isEmpty else { return trimmed }

        var output: [String] = []
        var numericRun: [String] = []
        func flushNumbers() {
            if !numericRun.isEmpty {
                output.append(numericRun.joined(separator: "."))
                numericRun.removeAll(keepingCapacity: true)
            }
        }

        for part in parts {
            let token = String(part)
            if token.allSatisfy(\.isNumber) {
                numericRun.append(token)
            } else {
                flushNumbers()
                output.append(token.prefix(1).uppercased() + token.dropFirst())
            }
        }
        flushNumbers()
        return output.joined(separator: " ")
    }
}
