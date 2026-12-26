import Foundation

public struct HTTPResponseData: Sendable, Equatable {
    public let statusCode: Int
    public let body: Data
    public let headers: [String: String]

    public init(statusCode: Int, body: Data, headers: [String: String] = [:]) {
        self.statusCode = statusCode
        self.body = body
        self.headers = headers
    }
}

public protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponseData
}

public struct URLSessionHTTPClient: HTTPClient {
    public init() {}

    public func send(_ request: URLRequest) async throws -> HTTPResponseData {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        var headerMap: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let k = key as? String, let v = value as? String {
                headerMap[k.lowercased()] = v
            }
        }
        return HTTPResponseData(statusCode: http.statusCode, body: data, headers: headerMap)
    }
}

public struct ProbeClassification: Sendable, Equatable {
    public let kind: RouteProbeKind
    public let reason: String

    public init(kind: RouteProbeKind, reason: String) {
        self.kind = kind
        self.reason = reason
    }
}

public enum RouteProbeClassifier {
    public static func extractError(from data: Data) -> (code: String, message: String) {
        let text = String(decoding: data.prefix(4096), as: UTF8.self)
        if let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
           let err = json["error"] as? [String: Any] {
            let code = (err["code"] as? String) ?? ""
            let msg = (err["message"] as? String) ?? text
            return (code, msg)
        }
        return ("", text)
    }

    public static func classifyHTTP(status: Int, errorCode: String = "", message: String = "") -> ProbeClassification {
        let low = message.lowercased()
        switch status {
        case 401:
            return ProbeClassification(kind: .routeDead, reason: "令牌无效(401)")
        case 402:
            return ProbeClassification(kind: .routeDead, reason: "余额不足(402)")
        case 403:
            if errorCode == "claude_code_required"
                || low.contains("official claude code")
                || low.contains("not recognized as claude code")
                || low.contains("官方 claude") {
                return ProbeClassification(kind: .cliOnly, reason: "需官方 CLI")
            }
            if low.contains("quota") || low.contains("insufficient") || low.contains("balance") {
                return ProbeClassification(kind: .routeDead, reason: "额度欠费(403)")
            }
            if low.contains("subscription") && !low.contains("disabled") {
                return ProbeClassification(kind: .routeDead, reason: "无有效订阅(403)")
            }
            if ["model", "group", "support", "分组", "支持"].contains(where: { low.contains($0) }) {
                return ProbeClassification(kind: .modelError, reason: "不支持该模型(403)")
            }
            return ProbeClassification(kind: .modelError, reason: "权限不足(403)")
        case 400:
            if ["官方 claude", "官方客户端", "claude 客户端", "official claude"].contains(where: { low.contains($0) }) {
                return ProbeClassification(kind: .cliOnly, reason: "需官方 CLI")
            }
            return ProbeClassification(kind: .modelError, reason: "不支持该模型(400)")
        case 429:
            if low.contains("quota") || low.contains("insufficient") || low.contains("balance") {
                return ProbeClassification(kind: .routeDead, reason: "额度不足(429)")
            }
            return ProbeClassification(kind: .rateLimit, reason: "限流繁忙(429)")
        case 404, 405:
            return ProbeClassification(kind: .modelError, reason: "接口不可用(\(status))")
        case 503:
            if ["busy", "overloaded", "繁忙"].contains(where: { low.contains($0) }) {
                return ProbeClassification(kind: .modelError, reason: "渠道繁忙(503)")
            }
            return ProbeClassification(kind: .modelError, reason: "无可用渠道(503)")
        default:
            return ProbeClassification(kind: .modelError, reason: "服务异常(\(status))")
        }
    }
}

public struct ModelCatalogFetchResult: Sendable, Equatable {
    public let ok: Bool
    public let reason: String
    public let networkSeen: Bool
    public let models: [String]
}

public struct RouteProbeOutcome: Sendable, Equatable {
    public let health: RouteHealth
    public let networkSeen: Bool
}

public typealias CLIProbeHandler = @Sendable (ResolvedRoute, String, Bool) async -> ProbeClassification

/// Pure Swift route prober using `ModelCatalog` as the single source of truth.
public struct RouteProber: Sendable {
    public static let context1MBeta = "context-1m-2025-08-07"
    public static let defaultCacheTTL: TimeInterval = 1800

    public let httpClient: any HTTPClient
    public let modelCatalog: ModelCatalog
    public let cliProbeHandler: CLIProbeHandler?
    public let cacheTTL: TimeInterval
    public let retryDelaySeconds: TimeInterval

    public init(
        httpClient: any HTTPClient = URLSessionHTTPClient(),
        modelCatalog: ModelCatalog? = nil,
        cliProbeHandler: CLIProbeHandler? = nil,
        cacheTTL: TimeInterval = RouteProber.defaultCacheTTL,
        retryDelaySeconds: TimeInterval = 0.55
    ) {
        self.httpClient = httpClient
        self.modelCatalog = modelCatalog ?? ModelCatalog.loadBundled() ?? ModelCatalog(
            preferredProbeModels: ["claude-sonnet-4-6"],
            families: []
        )
        self.cliProbeHandler = cliProbeHandler
        self.cacheTTL = cacheTTL
        self.retryDelaySeconds = retryDelaySeconds
    }

    public func fetchModelsCatalog(
        baseURL: String,
        apiKey: String = "",
        authToken: String = "",
        timeout: TimeInterval = 5.0
    ) async -> ModelCatalogFetchResult {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuth = authToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, (!trimmedKey.isEmpty || !trimmedAuth.isEmpty) else {
            return ModelCatalogFetchResult(ok: false, reason: "缺少地址或密钥", networkSeen: false, models: [])
        }
        let endpoint = base.hasSuffix("/v1") ? "\(base)/models" : "\(base)/v1/models"
        guard let url = URL(string: endpoint) else {
            return ModelCatalogFetchResult(ok: false, reason: "接口地址无效", networkSeen: false, models: [])
        }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue("claude-cli/2.1.0 (external, cli)", forHTTPHeaderField: "user-agent")
        if !trimmedKey.isEmpty { request.setValue(trimmedKey, forHTTPHeaderField: "x-api-key") }
        if !trimmedAuth.isEmpty { request.setValue("Bearer \(trimmedAuth)", forHTTPHeaderField: "authorization") }

        do {
            let response = try await httpClient.send(request)
            let rawText = String(decoding: response.body.prefix(65_536), as: UTF8.self)
            let trimmedLow = rawText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            guard (200..<300).contains(response.statusCode) else {
                if (response.statusCode == 404 || response.statusCode == 405), Self.looksLikeHTML(trimmedLow) {
                    return ModelCatalogFetchResult(ok: false, reason: "接口已下线(\(response.statusCode))", networkSeen: true, models: [])
                }
                let err = RouteProbeClassifier.extractError(from: response.body)
                let classified = RouteProbeClassifier.classifyHTTP(status: response.statusCode, errorCode: err.code, message: err.message)
                return ModelCatalogFetchResult(ok: false, reason: classified.reason, networkSeen: true, models: [])
            }

            if Self.looksLikeHTML(trimmedLow) {
                return ModelCatalogFetchResult(ok: false, reason: "接口返回网页(已失效)", networkSeen: true, models: [])
            }

            if let json = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
               let dataArray = json["data"] as? [[String: Any]] {
                let ids = dataArray.compactMap { $0["id"] as? String }.filter { !$0.isEmpty }
                if !ids.isEmpty {
                    return ModelCatalogFetchResult(ok: true, reason: "可用", networkSeen: true, models: ids)
                }
            }
            return ModelCatalogFetchResult(ok: false, reason: "无可用渠道(模型列表为空)", networkSeen: true, models: [])
        } catch let error as URLError {
            let reason: String
            switch error.code {
            case .timedOut: reason = "连接超时"
            case .notConnectedToInternet: reason = "网络未连接"
            case .cannotFindHost, .dnsLookupFailed: reason = "域名解析失败"
            case .cannotConnectToHost: reason = "无法连接服务器"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: reason = "TLS 安全连接失败"
            default: reason = "连接失败"
            }
            return ModelCatalogFetchResult(ok: false, reason: reason, networkSeen: false, models: [])
        } catch {
            return ModelCatalogFetchResult(ok: false, reason: "连接失败", networkSeen: false, models: [])
        }
    }

    /// Read-only GET `/v1/models` probe (zero token burn).
    public func probePassive(_ route: ResolvedRoute, previous: RouteHealth? = nil) async -> RouteProbeOutcome {
        let base = route.credentials.baseURL
        let apiKey = route.credentials.apiKey
        let authToken = route.credentials.authToken

        let start = ContinuousClock.now
        let catalog = await fetchModelsCatalog(baseURL: base, apiKey: apiKey, authToken: authToken)
        let elapsed = start.duration(to: .now).components
        let ms = Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
        var health = passiveHealth(route, previous: previous, catalog: catalog)
        health.check = RouteCheck(date: .now, milliseconds: catalog.networkSeen ? max(1, ms) : nil, reason: catalog.reason)
        return RouteProbeOutcome(health: health, networkSeen: catalog.networkSeen)
    }

    private func passiveHealth(_ route: ResolvedRoute, previous: RouteHealth?, catalog: ModelCatalogFetchResult) -> RouteHealth {
        guard catalog.ok else {
            return RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: catalog.reason, supports1M: false)
        }

        if let previous, !previous.ok {
            let stickyTags = ["欠费", "订阅", "令牌", "余额", "下线"]
            if stickyTags.contains(where: { previous.reason.contains($0) }) {
                return RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: previous.reason, supports1M: false)
            }
        }

        let listedSet = Set(catalog.models)
        var candidates = modelCatalog.allModels.map(\.id)
        let configured = route.entry.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty && configured.lowercased() != "auto" && !candidates.contains(configured) {
            candidates.append(configured)
        }

        let prevErrors = previous?.modelErrors ?? [:]
        var supported: [String] = []
        var modelErrors: [String: String] = [:]

        for modelID in candidates {
            if !listedSet.contains(modelID) {
                modelErrors[modelID] = "未在模型列表中"
            } else if let prevErr = prevErrors[modelID] {
                modelErrors[modelID] = prevErr
            } else {
                supported.append(modelID)
            }
        }

        return RouteHealth(
            name: route.entry.name, host: route.entry.host, ok: !supported.isEmpty,
            reason: supported.isEmpty ? "无匹配可用模型" : "可用",
            supportedModels: supported, modelErrors: modelErrors,
            supports1M: !supported.isEmpty && (previous?.supports1M ?? true),
            reason1M: previous?.reason1M ?? ""
        )
    }

    /// Active `/v1/messages` probe with optional CLI fallback and 1M context verification.
    public func probeDeep(_ route: ResolvedRoute) async -> RouteProbeOutcome {
        let base = route.credentials.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let apiKey = route.credentials.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let authToken = route.credentials.authToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, (!apiKey.isEmpty || !authToken.isEmpty) else {
            return RouteProbeOutcome(
                health: RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: "缺少地址或密钥", supports1M: false, reason1M: "缺少配置"),
                networkSeen: false
            )
        }

        let messagesEndpoint = base.hasSuffix("/v1") ? "\(base)/messages" : "\(base)/v1/messages"
        let catalog = await fetchModelsCatalog(baseURL: base, apiKey: apiKey, authToken: authToken, timeout: 4.5)
        var networkSeen = catalog.networkSeen
        if !catalog.ok && catalog.reason.contains("接口返回网页") {
            return RouteProbeOutcome(
                health: RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: catalog.reason, supports1M: false),
                networkSeen: true
            )
        }
        if !catalog.ok && catalog.reason.contains("接口已下线") {
            return RouteProbeOutcome(
                health: RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: catalog.reason, supports1M: false),
                networkSeen: true
            )
        }

        let listedModels = catalog.models
        let configured = route.entry.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let gateModel: String
        if !configured.isEmpty && !configured.lowercased().contains("[1m]") && (listedModels.isEmpty || listedModels.contains(configured)) {
            gateModel = configured
        } else if let preferred = modelCatalog.preferredProbeModels.first(where: { listedModels.contains($0) }) {
            gateModel = preferred
        } else if let firstListed = listedModels.first {
            gateModel = firstListed
        } else {
            gateModel = modelCatalog.preferredProbeModels.first ?? "claude-sonnet-4-6"
        }

        let gate = await probeMessage(
            endpoint: messagesEndpoint,
            apiKey: apiKey,
            authToken: authToken,
            model: gateModel,
            beta1M: false,
            timeout: 9.0,
            retries: 1
        )
        networkSeen = networkSeen || gate.networkSeen

        if !networkSeen && gate.classification.kind == .networkError {
            return RouteProbeOutcome(
                health: RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: "连接失败(\(gate.classification.reason))", supports1M: false),
                networkSeen: false
            )
        }
        if gate.classification.kind == .routeDead {
            return RouteProbeOutcome(
                health: RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: gate.classification.reason, supports1M: false),
                networkSeen: true
            )
        }
        if gate.classification.kind == .modelError
            && listedModels.isEmpty
            && (gate.classification.reason == "接口不可用(404)" || gate.classification.reason == "接口不可用(405)") {
            return RouteProbeOutcome(
                health: RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: gate.classification.reason, supports1M: false),
                networkSeen: true
            )
        }

        var candidates = modelCatalog.allModels.map(\.id)
        if !configured.isEmpty && configured.lowercased() != "auto" && !candidates.contains(configured) {
            candidates.append(configured)
        }

        var supported = Set<String>()
        var modelErrors: [String: String] = [:]
        var cliTargets: [String] = []
        var deadReason: String?

        if gate.classification.kind == .cliOnly {
            cliTargets = candidates
        } else {
            if candidates.contains(gateModel) {
                if gate.classification.kind == .ok {
                    supported.insert(gateModel)
                } else {
                    modelErrors[gateModel] = gate.classification.reason
                }
            }

            let remaining = candidates.filter { $0 != gateModel }
            await withTaskGroup(of: (String, ProbeClassification, Bool).self) { group in
                for modelID in remaining {
                    group.addTask {
                        let result = await probeMessage(
                            endpoint: messagesEndpoint,
                            apiKey: apiKey,
                            authToken: authToken,
                            model: modelID,
                            beta1M: false,
                            timeout: 11.0,
                            retries: 1
                        )
                        return (modelID, result.classification, result.networkSeen)
                    }
                }
                for await (modelID, classification, seen) in group {
                    if seen { networkSeen = true }
                    switch classification.kind {
                    case .ok:
                        supported.insert(modelID)
                    case .cliOnly:
                        cliTargets.append(modelID)
                    case .routeDead:
                        if deadReason == nil { deadReason = classification.reason }
                        modelErrors[modelID] = classification.reason
                        group.cancelAll()
                    default:
                        modelErrors[modelID] = classification.reason
                    }
                }
            }
        }

        if let deadReason {
            return RouteProbeOutcome(
                health: RouteHealth(name: route.entry.name, host: route.entry.host, ok: false, reason: deadReason, supports1M: false),
                networkSeen: true
            )
        }

        if !cliTargets.isEmpty {
            if let cliProbeHandler {
                for modelID in cliTargets {
                    let result = await cliProbeHandler(route, modelID, false)
                    if result.kind == .ok {
                        supported.insert(modelID)
                    } else {
                        modelErrors[modelID] = result.reason
                    }
                }
            } else if !listedModels.isEmpty {
                let listedSet = Set(listedModels)
                for modelID in cliTargets {
                    if listedSet.contains(modelID) {
                        supported.insert(modelID)
                    } else {
                        modelErrors[modelID] = "未在模型列表中"
                    }
                }
            } else {
                for modelID in cliTargets {
                    modelErrors[modelID] = "需官方 CLI"
                }
            }
        }

        let repModel = modelCatalog.preferredProbeModels.first(where: { supported.contains($0) && !$0.lowercased().contains("[1m]") })
            ?? (supported.contains(gateModel) ? gateModel : supported.sorted().first)

        let supports1M: Bool
        let reason1M: String
        if let repModel {
            if gate.classification.kind == .cliOnly, let cliProbeHandler {
                let res = await cliProbeHandler(route, repModel, true)
                supports1M = res.kind == .ok
                reason1M = supports1M ? "" : "暂不支持 1M(\(res.reason))"
            } else {
                let res = await probeMessage(
                    endpoint: messagesEndpoint,
                    apiKey: apiKey,
                    authToken: authToken,
                    model: repModel,
                    beta1M: true,
                    timeout: 11.0,
                    retries: 1
                )
                if res.classification.kind == .cliOnly, let cliProbeHandler {
                    let cliRes = await cliProbeHandler(route, repModel, true)
                    supports1M = cliRes.kind == .ok
                    reason1M = supports1M ? "" : "暂不支持 1M(\(cliRes.reason))"
                } else {
                    supports1M = res.classification.kind == .ok || res.classification.kind == .cliOnly
                    reason1M = supports1M ? "" : "暂不支持 1M(\(res.classification.reason))"
                }
            }
        } else {
            supports1M = false
            reason1M = "暂不支持 1M"
        }

        let orderedSupported = candidates.filter { supported.contains($0) }
        if !orderedSupported.isEmpty {
            return RouteProbeOutcome(
                health: RouteHealth(
                    name: route.entry.name,
                    host: route.entry.host,
                    ok: true,
                    reason: "可用",
                    supportedModels: orderedSupported,
                    modelErrors: modelErrors,
                    supports1M: supports1M,
                    reason1M: reason1M
                ),
                networkSeen: networkSeen
            )
        }

        let fallbackReason = gate.classification.kind != .ok
            ? gate.classification.reason
            : (modelErrors.values.first ?? "无可用模型")
        return RouteProbeOutcome(
            health: RouteHealth(
                name: route.entry.name,
                host: route.entry.host,
                ok: false,
                reason: fallbackReason,
                supportedModels: [],
                modelErrors: modelErrors,
                supports1M: false,
                reason1M: reason1M
            ),
            networkSeen: networkSeen
        )
    }

    public func verifyRoutes(
        _ routes: [ResolvedRoute],
        cacheStore: HealthCacheStore,
        force: Bool = false,
        deep: Bool = false,
        now: Date = .now
    ) async -> VerificationReport {
        let existingCache = cacheStore.load()
        let prevResults = existingCache?.results ?? [:]

        if !force && !deep, let existingCache,
           now.timeIntervalSince(existingCache.checkedAt) < cacheTTL,
           routes.allSatisfy({ prevResults[$0.id] != nil }) {
            return buildReport(routes: routes, results: prevResults, checkedAt: existingCache.checkedAt, isOffline: false)
        }

        var results: [String: RouteHealth] = [:]
        var anyNetwork = false

        await withTaskGroup(of: (String, RouteProbeOutcome).self) { group in
            for route in routes {
                let prev = prevResults[route.id]
                group.addTask {
                    let outcome = deep
                        ? await probeDeep(route)
                        : await probePassive(route, previous: prev)
                    return (route.id, outcome)
                }
            }
            for await (id, outcome) in group {
                if outcome.networkSeen { anyNetwork = true }
                results[id] = outcome.health
            }
        }

        if !anyNetwork && !routes.isEmpty {
            if let existingCache, routes.allSatisfy({ prevResults[$0.id] != nil }) {
                // Preserve launch eligibility, but never present stale latency as the latest attempt.
                var fallback = prevResults
                for (id, result) in results { fallback[id]?.check = result.check }
                return buildReport(routes: routes, results: fallback, checkedAt: existingCache.checkedAt, isOffline: true)
            }
            let fallback = routes.map { route in
                var entry = route.entry
                entry.check = results[route.id]?.check
                return entry
            }
            return VerificationReport(routes: fallback, removed: [], total: routes.count, checkedAt: now, isOffline: true)
        }

        try? cacheStore.save(HealthCacheDocument(checkedAt: now, results: results))
        return buildReport(routes: routes, results: results, checkedAt: now, isOffline: false)
    }

    private func buildReport(
        routes: [ResolvedRoute],
        results: [String: RouteHealth],
        checkedAt: Date,
        isOffline: Bool
    ) -> VerificationReport {
        var usable: [RouteEntry] = []
        var removed: [RemovedRoute] = []
        for route in routes {
            if let health = results[route.id], health.ok {
                usable.append(route.entry.applying(health: health))
            } else {
                removed.append(
                    RemovedRoute(
                        id: route.id,
                        name: route.entry.name,
                        host: route.entry.host,
                        reason: results[route.id]?.reason ?? "不可用",
                        check: results[route.id]?.check
                    )
                )
            }
        }
        return VerificationReport(
            routes: usable,
            removed: removed,
            total: routes.count,
            checkedAt: checkedAt,
            isOffline: isOffline
        )
    }

    private func probeMessage(
        endpoint: String,
        apiKey: String,
        authToken: String,
        model: String,
        beta1M: Bool,
        timeout: TimeInterval,
        retries: Int
    ) async -> (classification: ProbeClassification, networkSeen: Bool) {
        var last = await probeMessageOnce(
            endpoint: endpoint,
            apiKey: apiKey,
            authToken: authToken,
            model: model,
            beta1M: beta1M,
            timeout: timeout
        )
        for _ in 0..<retries {
            guard last.classification.kind == .rateLimit || last.classification.kind == .networkError else {
                break
            }
            if retryDelaySeconds > 0 {
                try? await Task.sleep(for: .seconds(retryDelaySeconds))
            }
            let retry = await probeMessageOnce(
                endpoint: endpoint,
                apiKey: apiKey,
                authToken: authToken,
                model: model,
                beta1M: beta1M,
                timeout: max(timeout, 12.0)
            )
            last = (retry.classification, last.networkSeen || retry.networkSeen)
        }
        return last
    }

    private func probeMessageOnce(
        endpoint: String,
        apiKey: String,
        authToken: String,
        model: String,
        beta1M: Bool,
        timeout: TimeInterval
    ) async -> (classification: ProbeClassification, networkSeen: Bool) {
        guard let url = URL(string: endpoint) else {
            return (ProbeClassification(kind: .modelError, reason: "接口地址无效"), false)
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("claude-cli/2.1.0 (external, cli)", forHTTPHeaderField: "user-agent")
        request.setValue("cli", forHTTPHeaderField: "x-app")
        if !apiKey.isEmpty { request.setValue(apiKey, forHTTPHeaderField: "x-api-key") }
        if !authToken.isEmpty { request.setValue("Bearer \(authToken)", forHTTPHeaderField: "authorization") }
        if beta1M { request.setValue(Self.context1MBeta, forHTTPHeaderField: "anthropic-beta") }

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 1,
            "system": [["type": "text", "text": "You are Claude Code, Anthropic's official CLI for Claude."]],
            "metadata": [
                "user_id": "user_0000000000000000000000000000000000000000000000000000000000000000_account__session_00000000-0000-0000-0000-000000000000"
            ],
            "messages": [["role": "user", "content": [["type": "text", "text": "hi"]]]]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let response = try await httpClient.send(request)
            guard (200..<300).contains(response.statusCode) else {
                let err = RouteProbeClassifier.extractError(from: response.body)
                return (RouteProbeClassifier.classifyHTTP(status: response.statusCode, errorCode: err.code, message: err.message), true)
            }
            let text = String(decoding: response.body.prefix(4096), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.looksLikeHTML(text.lowercased()) {
                return (ProbeClassification(kind: .modelError, reason: "返回异常网页"), true)
            }
            guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                return (ProbeClassification(kind: .modelError, reason: "响应格式异常"), true)
            }
            if let err = json["error"] as? [String: Any] {
                let code = (err["code"] as? String) ?? ""
                let msg = (err["message"] as? String) ?? text
                let classified = RouteProbeClassifier.classifyHTTP(status: response.statusCode, errorCode: code, message: msg)
                return (classified.kind == .ok ? ProbeClassification(kind: .modelError, reason: classified.reason) : classified, true)
            }
            if (json["type"] as? String) == "error" || json["error"] != nil {
                return (ProbeClassification(kind: .modelError, reason: "接口返回错误"), true)
            }
            return (ProbeClassification(kind: .ok, reason: "可用"), true)
        } catch let error as URLError where error.code == .timedOut {
            return (ProbeClassification(kind: .networkError, reason: "请求超时"), false)
        } catch {
            return (ProbeClassification(kind: .networkError, reason: "请求异常"), false)
        }
    }

    private static func looksLikeHTML(_ lowercasedText: String) -> Bool {
        lowercasedText.hasPrefix("<!doctype") || lowercasedText.hasPrefix("<html")
    }
}
