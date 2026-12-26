import Foundation

public struct ParsedRouteDraft: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let host: String
    public let baseURL: String
    public let topUpURL: String
    public let key: String
    public let keyMasked: String
    public let model: String
    public let alreadyExists: Bool

    public init(
        id: String,
        name: String,
        host: String,
        baseURL: String,
        topUpURL: String,
        key: String,
        keyMasked: String,
        model: String,
        alreadyExists: Bool
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.baseURL = baseURL
        self.topUpURL = topUpURL
        self.key = key
        self.keyMasked = keyMasked
        self.model = model
        self.alreadyExists = alreadyExists
    }
}

public struct ProbedRouteCandidate: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let host: String
    public let baseURL: String
    public let topUpURL: String
    public let key: String
    public let keyMasked: String
    public let suggestedModel: String
    public let ok: Bool
    public let reason: String
    public let models: [String]
    public let claudeModels: [String]
    public let otherModels: [String]
    public let isClaudeReady: Bool
    public let alreadyExists: Bool
}

public enum RouteParseStage: String, Codable, Sendable, Equatable {
    case empty
    case missingKey = "missing_key"
    case missingURL = "missing_url"
    case parsed
    case ok
    case nonClaude = "non_claude"
    case probeFailed = "probe_failed"
}

public struct RouteParseDiagnostics: Sendable, Equatable {
    public let urls: [String]
    public let keysCount: Int
    public let keysMasked: [String]
    public let stage: RouteParseStage
    public let summary: String
}

public struct RouteParseResult: Sendable, Equatable {
    public let drafts: [ParsedRouteDraft]
    public let diagnostics: RouteParseDiagnostics
}

public struct RouteParseProbeResult: Sendable, Equatable {
    public let candidates: [ProbedRouteCandidate]
    public let diagnostics: RouteParseDiagnostics
}

/// Pure Swift loose-text parser for pasted JSON, shell exports, curl headers, or mixed chat snippets.
public enum RouteTextParser {
    private static let fencedBlockEdgeRegex = try! NSRegularExpression(
        pattern: #"^\s*```[A-Za-z0-9_-]*\s*|\s*```\s*$"#
    )
    private static let jsonSnippetRegex = try! NSRegularExpression(
        pattern: #"\{[^{}]*["']env["']\s*:\s*\{[^{}]+\}[^{}]*\}|\{[^{}]+\}"#,
        options: [.dotMatchesLineSeparators]
    )
    private static let lineCommentRegex = try! NSRegularExpression(
        pattern: #"(^|[\s,{])//[^\n]*$"#,
        options: [.anchorsMatchLines]
    )
    private static let trailingCommaRegex = try! NSRegularExpression(
        pattern: #",\s*([}\]])"#
    )
    private static let explicitURLRegex = try! NSRegularExpression(
        pattern: #"https?://[A-Za-z0-9.-]+(?::\d+)?(?:/[^\s"'`,;<>)}\](]*)?"#
    )
    private static let bareDomainRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9@._/-])((?:localhost|127\.0\.0\.1)(?::\d+)?(?:/[^\s"'`,;<>)}\](]*)?|(?:[A-Za-z0-9-]+\.)+(?:com|ai|cn|dev|io|net|org|top|do|chat|edu\.cn|app|cc|vip|xyz|me|co|club|cloud|tech|site|shop|ink|live|run|one|pro)(?::\d+)?(?:/[^\s"'`,;<>)}\](]*)?)(?![A-Za-z0-9._-])"#,
        options: [.caseInsensitive]
    )
    private static let ignoredFileExtensionRegex = try! NSRegularExpression(
        pattern: #"\.(?:json|py|swift|sh|txt|md|js|ts|png|jpg|jpeg|log|ya?ml)$"#,
        options: [.caseInsensitive]
    )
    private static let prefixedKeyRegex = try! NSRegularExpression(
        pattern: #"(?:sk|cr|rk|ak|pk|ms|ghp|xai|gsk|pplx)[_-][A-Za-z0-9_-]{12,}(?:\s*[\(（]\s*([^\)）\s]{1,12})\s*[\)）])?"#
    )
    private static let assignedKeyRegex = try! NSRegularExpression(
        pattern: #"(?:ANTHROPIC_AUTH_TOKEN|ANTHROPIC_API_KEY|OPENAI_API_KEY|AUTH_TOKEN|API_KEY|ACCESS_TOKEN|SECRET_KEY|TOKEN|KEY)\s*[:=]\s*["']?((?!https?://|\$)[A-Za-z0-9_.-]{12,})["']?"#,
        options: [.caseInsensitive]
    )
    private static let headerKeyRegex = try! NSRegularExpression(
        pattern: #"(?:Authorization\s*:\s*Bearer|x-api-key\s*:)\s*["']?((?!\$)[A-Za-z0-9_.-]{12,})["']?"#,
        options: [.caseInsensitive]
    )

    public static func parseText(_ rawInput: String, existingIDs: Set<String> = []) -> RouteParseResult {
        var text = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        text = replacingMatches(fencedBlockEdgeRegex, in: text, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else {
            return RouteParseResult(
                drafts: [],
                diagnostics: RouteParseDiagnostics(
                    urls: [],
                    keysCount: 0,
                    keysMasked: [],
                    stage: .empty,
                    summary: L("输入为空，请粘贴链接与 API Key", "Paste a URL and API key.")
                )
            )
        }

        struct RawCandidate {
            let endpoint: NormalizedEndpoint
            let key: String
            let note: String
            let model: String
        }

        var rawCandidates: [RawCandidate] = []

        // 1. JSON / loose JS object snippets
        for match in matches(jsonSnippetRegex, in: text) {
            guard let snippet = substring(text, match.range),
                  let object = parseLooseJSONObject(snippet) else {
                continue
            }
            let envDict = (object["env"] as? [String: Any]) ?? object
            var lowered: [String: String] = [:]
            for (k, v) in envDict {
                if let str = v as? String {
                    lowered[k.lowercased()] = str.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            let urlValue = firstNonEmpty(in: lowered, keys: [
                "anthropic_base_url", "openai_base_url", "base_url", "baseurl",
                "apibase", "api_base", "endpoint", "url"
            ])
            let keyValue = firstNonEmpty(in: lowered, keys: [
                "anthropic_auth_token", "anthropic_api_key", "openai_api_key",
                "api_key", "apikey", "auth_token", "authtoken", "access_token",
                "token", "key"
            ])
            let modelValue = firstNonEmpty(in: lowered, keys: ["anthropic_model", "model"])

            if !urlValue.isEmpty, !keyValue.isEmpty, let endpoint = URLNormalizer.normalize(urlValue) {
                rawCandidates.append(RawCandidate(endpoint: endpoint, key: keyValue, note: "", model: modelValue))
            }
        }

        // 2. General text extraction (shell export, curl header, bare domain, mixed chat)
        let extractedURLs = extractURLs(from: text)
        let extractedKeys = extractKeys(from: text)
        if rawCandidates.isEmpty, !extractedURLs.isEmpty, !extractedKeys.isEmpty {
            if extractedURLs.count == 1 {
                let endpoint = extractedURLs[0]
                for (key, note) in extractedKeys {
                    rawCandidates.append(RawCandidate(endpoint: endpoint, key: key, note: note, model: ""))
                }
            } else {
                for (index, item) in extractedKeys.enumerated() {
                    let endpoint = extractedURLs[min(index, extractedURLs.count - 1)]
                    rawCandidates.append(RawCandidate(endpoint: endpoint, key: item.key, note: item.note, model: ""))
                }
            }
        }

        // Deduplicate by (host, key)
        var seenPairs = Set<String>()
        var drafts: [ParsedRouteDraft] = []
        for candidate in rawCandidates {
            let pairKey = "\(candidate.endpoint.host)\0\(candidate.key)"
            guard seenPairs.insert(pairKey).inserted else { continue }
            let id = RouteID.make(host: candidate.endpoint.host, secret: candidate.key)
            drafts.append(
                ParsedRouteDraft(
                    id: id,
                    name: URLNormalizer.defaultDisplayName(forHost: candidate.endpoint.host, note: candidate.note),
                    host: candidate.endpoint.host,
                    baseURL: candidate.endpoint.apiBase,
                    topUpURL: candidate.endpoint.topUpURL,
                    key: candidate.key,
                    keyMasked: SecretMasker.mask(candidate.key),
                    model: candidate.model,
                    alreadyExists: existingIDs.contains(id)
                )
            )
        }

        let diagURLs = drafts.isEmpty ? extractedURLs.map(\.apiBase) : drafts.map(\.baseURL)
        let diagKeys = drafts.isEmpty ? extractedKeys.map { SecretMasker.mask($0.key) } : drafts.map(\.keyMasked)

        if drafts.isEmpty {
            let stage: RouteParseStage
            let summary: String
            if !diagURLs.isEmpty && diagKeys.isEmpty {
                stage = .missingKey
                summary = L("仅识别到接口地址（\(diagURLs[0])），未检测到 API Key，请补充密钥", "Found \(diagURLs[0]). Add an API key.")
            } else if !diagKeys.isEmpty && diagURLs.isEmpty {
                stage = .missingURL
                summary = L("仅识别到 \(diagKeys.count) 把密钥（\(diagKeys[0])），未检测到接口地址或域名", "Found \(diagKeys.count) key(s) (\(diagKeys[0])). Add an endpoint or domain.")
            } else {
                stage = .empty
                summary = L("未识别出链接或密钥：请粘贴接口地址（如 api.example.com）与 API Key", "Paste an endpoint such as api.example.com and an API key.")
            }
            return RouteParseResult(
                drafts: [],
                diagnostics: RouteParseDiagnostics(
                    urls: diagURLs,
                    keysCount: diagKeys.count,
                    keysMasked: diagKeys,
                    stage: stage,
                    summary: summary
                )
            )
        }

        return RouteParseResult(
            drafts: drafts,
            diagnostics: RouteParseDiagnostics(
                urls: diagURLs,
                keysCount: drafts.count,
                keysMasked: diagKeys,
                stage: .parsed,
                summary: L("已识别 \(drafts.count) 条配置", "Routes found: \(drafts.count)")
            )
        )
    }

    public static func parseAndProbe(
        _ rawInput: String,
        existingIDs: Set<String> = [],
        prober: RouteProber,
        modelCatalog: ModelCatalog? = nil
    ) async -> RouteParseProbeResult {
        let parsed = parseText(rawInput, existingIDs: existingIDs)
        guard !parsed.drafts.isEmpty else {
            return RouteParseProbeResult(candidates: [], diagnostics: parsed.diagnostics)
        }

        let preferredOrder = modelCatalog?.preferredProbeModels ?? []
        var candidates: [ProbedRouteCandidate] = []
        await withTaskGroup(of: (Int, ProbedRouteCandidate).self) { group in
            for (index, draft) in parsed.drafts.enumerated() {
                group.addTask {
                    let catalog = await prober.fetchModelsCatalog(
                        baseURL: draft.baseURL,
                        apiKey: draft.key,
                        authToken: draft.key,
                        timeout: 5.0
                    )
                    let claudeModels = catalog.models.filter { model in
                        let low = model.lowercased()
                        return low.contains("claude")
                            || low.contains("sonnet")
                            || low.contains("opus")
                            || low.contains("haiku")
                            || low.contains("fable")
                    }
                    let claudeSet = Set(claudeModels)
                    let otherModels = catalog.models.filter { !claudeSet.contains($0) }
                    let suggested = !draft.model.isEmpty
                        ? draft.model
                        : (preferredOrder.first(where: { catalog.models.contains($0) })
                            ?? claudeModels.first
                            ?? otherModels.first
                            ?? "")
                    let isClaudeReady = !claudeModels.isEmpty || (catalog.models.isEmpty && catalog.ok)
                    let probed = ProbedRouteCandidate(
                        id: draft.id,
                        name: draft.name,
                        host: draft.host,
                        baseURL: draft.baseURL,
                        topUpURL: draft.topUpURL,
                        key: draft.key,
                        keyMasked: draft.keyMasked,
                        suggestedModel: suggested,
                        ok: catalog.ok,
                        reason: catalog.reason,
                        models: Array(catalog.models.prefix(24)),
                        claudeModels: Array(claudeModels.prefix(16)),
                        otherModels: Array(otherModels.prefix(12)),
                        isClaudeReady: isClaudeReady,
                        alreadyExists: draft.alreadyExists
                    )
                    return (index, probed)
                }
            }
            var indexed: [(Int, ProbedRouteCandidate)] = []
            for await pair in group {
                indexed.append(pair)
            }
            candidates = indexed.sorted(by: { $0.0 < $1.0 }).map(\.1)
        }

        let claudeOK = candidates.filter { $0.ok && $0.isClaudeReady }.count
        let anyOK = candidates.filter(\.ok).count
        let stage: RouteParseStage
        let summary: String
        if claudeOK > 0 {
            stage = .ok
            summary = L("探测成功：识别 \(candidates.count) 条，\(claudeOK) 条支持 Claude 模型", "Routes checked: \(candidates.count). With Claude support: \(claudeOK).")
        } else if anyOK > 0 {
            stage = .nonClaude
            summary = L("接口连通（\(anyOK)/\(candidates.count)），返回非 Claude 模型列表", "Connected (\(anyOK)/\(candidates.count)), but no Claude models found.")
        } else {
            stage = .probeFailed
            let firstReason = candidates.first?.reason ?? L("不可达", "Unreachable")
            summary = L("已识别 \(candidates.count) 条配置，但 /v1/models 探测失败（\(firstReason)）", "Found \(candidates.count) routes. /v1/models failed (\(routeMessage(firstReason))).")
        }

        return RouteParseProbeResult(
            candidates: candidates,
            diagnostics: RouteParseDiagnostics(
                urls: parsed.diagnostics.urls,
                keysCount: candidates.count,
                keysMasked: parsed.diagnostics.keysMasked,
                stage: stage,
                summary: summary
            )
        )
    }

    private static func extractURLs(from text: String) -> [NormalizedEndpoint] {
        var urls: [NormalizedEndpoint] = []
        var seenBases = Set<String>()

        func appendCandidate(_ candidate: String) {
            let low = candidate.lowercased()
            if low.contains("schemastore.org") || (low.contains("anthropic.com/") && !low.contains("api.")) {
                return
            }
            guard let normalized = URLNormalizer.normalize(candidate),
                  seenBases.insert(normalized.apiBase).inserted else {
                return
            }
            urls.append(normalized)
        }

        for match in matches(explicitURLRegex, in: text) {
            if let value = substring(text, match.range) {
                appendCandidate(value)
            }
        }

        if urls.isEmpty {
            for match in matches(bareDomainRegex, in: text) {
                guard let value = substring(text, match.range(at: 1)) else { continue }
                let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
                let fullRange = NSRange(trimmed.startIndex..., in: trimmed)
                if ignoredFileExtensionRegex.firstMatch(in: trimmed, range: fullRange) != nil {
                    continue
                }
                appendCandidate(trimmed)
            }
        }

        return urls
    }

    private static func extractKeys(from text: String) -> [(key: String, note: String)] {
        var results: [(String, String)] = []
        var seen = Set<String>()

        func record(_ rawKey: String, note: String = "") {
            var cleaned = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            while let last = cleaned.last, ".,;\"'".contains(last) {
                cleaned.removeLast()
            }
            guard !cleaned.isEmpty,
                  !cleaned.hasPrefix("$"),
                  !cleaned.lowercased().hasPrefix("http"),
                  seen.insert(cleaned).inserted else {
                return
            }
            results.append((cleaned, note.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        for match in matches(prefixedKeyRegex, in: text) {
            guard let full = substring(text, match.range) else { continue }
            let note = match.range(at: 1).location != NSNotFound ? (substring(text, match.range(at: 1)) ?? "") : ""
            if let parenIndex = full.firstIndex(where: { $0 == "(" || $0 == "（" }) {
                record(String(full[..<parenIndex]), note: note)
            } else {
                record(full, note: note)
            }
        }

        for regex in [assignedKeyRegex, headerKeyRegex] {
            for match in matches(regex, in: text) {
                if let key = substring(text, match.range(at: 1)) {
                    record(key)
                }
            }
        }

        return results
    }

    private static func parseLooseJSONObject(_ blob: String) -> [String: Any]? {
        if let data = blob.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        var cleaned = replacingMatches(lineCommentRegex, in: blob, withTemplate: "$1")
        cleaned = replacingMatches(trailingCommaRegex, in: cleaned, withTemplate: "$1")
        if let data = cleaned.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        if cleaned.contains("'") && !cleaned.contains("\"") {
            let replaced = cleaned.replacingOccurrences(of: "'", with: "\"")
            if let data = replaced.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return obj
            }
        }
        return nil
    }

    private static func firstNonEmpty(in dict: [String: String], keys: [String]) -> String {
        for key in keys {
            if let value = dict[key], !value.isEmpty {
                return value
            }
        }
        return ""
    }

    private static func matches(_ regex: NSRegularExpression, in text: String) -> [NSTextCheckingResult] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func substring(_ text: String, _ nsRange: NSRange) -> String? {
        guard let range = Range(nsRange, in: text) else { return nil }
        return String(text[range])
    }

    private static func replacingMatches(_ regex: NSRegularExpression, in text: String, withTemplate template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}
