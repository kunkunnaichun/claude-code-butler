import Foundation
import Testing
@testable import ButlerCore

final class MockHTTPClient: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: @Sendable (URLRequest) throws -> HTTPResponseData
    private(set) var requests: [URLRequest] = []

    init(_ handler: @escaping @Sendable (URLRequest) throws -> HTTPResponseData) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        lock.withLock { requests.append(request) }
        return try handler(request)
    }
}

@Suite("M2 Route Prober")
struct RouteProberTests {
    private let testCatalog = ModelCatalog(
        preferredProbeModels: ["claude-sonnet-5"],
        families: [
            ModelFamily(id: "sonnet", displayName: "Sonnet", models: [ModelEntry(id: "claude-sonnet-5", label: "Sonnet 5")]),
            ModelFamily(id: "opus", displayName: "Opus", models: [ModelEntry(id: "claude-opus-5-5", label: "Opus 5.5")])
        ]
    )

    private func makeRoute(id: String = "provider:test", host: String = "api.example.com") -> ResolvedRoute {
        ResolvedRoute(
            entry: RouteEntry(
                id: id,
                name: "Test Route",
                host: host,
                baseURL: "https://\(host)",
                topUpURL: "https://\(host)",
                model: "claude-sonnet-5",
                source: .managed
            ),
            credentials: RouteCredentials(baseURL: "https://\(host)", authToken: "sk-test-1234567890", model: "claude-sonnet-5")
        )
    }

    @Test("Classifies HTTP status codes accurately")
    func classifiesStatuses() {
        #expect(RouteProbeClassifier.classifyHTTP(status: 401).kind == .routeDead)
        #expect(RouteProbeClassifier.classifyHTTP(status: 402).kind == .routeDead)
        #expect(RouteProbeClassifier.classifyHTTP(status: 403, errorCode: "claude_code_required").kind == .cliOnly)
        #expect(RouteProbeClassifier.classifyHTTP(status: 403, message: "insufficient quota").kind == .routeDead)
        #expect(RouteProbeClassifier.classifyHTTP(status: 403, message: "model not supported").kind == .modelError)
        #expect(RouteProbeClassifier.classifyHTTP(status: 400, message: "official claude only").kind == .cliOnly)
        #expect(RouteProbeClassifier.classifyHTTP(status: 429, message: "quota exceeded").kind == .routeDead)
        #expect(RouteProbeClassifier.classifyHTTP(status: 429, message: "rate limit").kind == .rateLimit)
        #expect(RouteProbeClassifier.classifyHTTP(status: 404).kind == .modelError)
        #expect(RouteProbeClassifier.classifyHTTP(status: 503, message: "channel busy").reason == "渠道繁忙(503)")
    }

    @Test("Passive probe filters supported models from /v1/models and preserves sticky dead errors")
    func passiveProbeBehavior() async {
        let mock = MockHTTPClient { _ in
            HTTPResponseData(statusCode: 200, body: Data(#"{"data":[{"id":"claude-sonnet-5"}]}"#.utf8))
        }
        let prober = RouteProber(httpClient: mock, modelCatalog: testCatalog, retryDelaySeconds: 0)
        let route = makeRoute()

        let okOutcome = await prober.probePassive(route)
        #expect(okOutcome.health.ok == true)
        #expect(okOutcome.health.supportedModels == ["claude-sonnet-5"])
        #expect(okOutcome.health.modelErrors["claude-opus-5-5"] == "未在模型列表中")

        let stickyPrev = RouteHealth(name: "Test", host: "api.example.com", ok: false, reason: "余额不足(402)")
        let stickyOutcome = await prober.probePassive(route, previous: stickyPrev)
        #expect(stickyOutcome.health.ok == false)
        #expect(stickyOutcome.health.reason == "余额不足(402)")
    }

    @Test("Deep probe falls back to CLI probe handler on cli_only and verifies 1M beta")
    func deepProbeCLIOnlyAnd1M() async {
        let mock = MockHTTPClient { request in
            if request.url?.path.hasSuffix("/models") == true {
                return HTTPResponseData(statusCode: 200, body: Data(#"{"data":[{"id":"claude-sonnet-5"},{"id":"claude-opus-5-5"}]}"#.utf8))
            }
            return HTTPResponseData(
                statusCode: 403,
                body: Data(#"{"error":{"code":"claude_code_required","message":"Official Claude Code required"}}"#.utf8)
            )
        }

        let prober = RouteProber(
            httpClient: mock,
            modelCatalog: testCatalog,
            cliProbeHandler: { _, model, beta1M in
                if beta1M { return ProbeClassification(kind: .ok, reason: "可用(CLI)") }
                return model == "claude-sonnet-5"
                    ? ProbeClassification(kind: .ok, reason: "可用(CLI)")
                    : ProbeClassification(kind: .modelError, reason: "不支持该模型(403)")
            },
            retryDelaySeconds: 0
        )

        let outcome = await prober.probeDeep(makeRoute())
        #expect(outcome.health.ok == true)
        #expect(outcome.health.supportedModels == ["claude-sonnet-5"])
        #expect(outcome.health.supports1M == true)
    }

    @Test("verifyRoutes honors TTL cache and reports offline when no network is seen")
    func verifyRoutesCachingAndOffline() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-verify-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let cache = HealthCacheStore(paths: StoragePaths(bundleIdentifier: "io.github.test.butler", homeDirectory: root))
        let route = makeRoute()
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)

        let offlineClient = MockHTTPClient { _ in throw URLError(.notConnectedToInternet) }
        let offlineProber = RouteProber(httpClient: offlineClient, modelCatalog: testCatalog, retryDelaySeconds: 0)
        let offlineReport = await offlineProber.verifyRoutes([route], cacheStore: cache, now: t0)
        #expect(offlineReport.isOffline == true)
        #expect(offlineReport.routes.count == 1)

        let onlineClient = MockHTTPClient { _ in
            HTTPResponseData(statusCode: 200, body: Data(#"{"data":[{"id":"claude-sonnet-5"}]}"#.utf8))
        }
        let onlineProber = RouteProber(httpClient: onlineClient, modelCatalog: testCatalog, cacheTTL: 1800, retryDelaySeconds: 0)
        let fresh = await onlineProber.verifyRoutes([route], cacheStore: cache, now: t0)
        #expect(fresh.isOffline == false)
        #expect(fresh.routes.count == 1)
        let requestsAfterFresh = onlineClient.requests.count

        let cached = await onlineProber.verifyRoutes([route], cacheStore: cache, now: t0.addingTimeInterval(60))
        #expect(cached.routes.count == 1)
        #expect(onlineClient.requests.count == requestsAfterFresh)
    }
}
