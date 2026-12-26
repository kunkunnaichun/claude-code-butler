import AppKit
import SwiftUI
import ButlerCore
import ButlerDesignSystem
import Testing
@testable import ClaudeCodeButlerApp

private struct BalanceStub: HTTPClient {
    var status = 200
    var beforeReturn: @Sendable () async -> Void = {}
    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        await beforeReturn()
        return .init(statusCode: status, body: Data(#"{"data":[{"balance":"42.75"}]}"#.utf8))
    }
}

@MainActor
struct RouteBalanceTests {
    let custom = BalanceConfig(path: "/api/balance", field: "data.0.balance", currency: "CNY", auth: .apiKey)
    func response(_ json: String) -> HTTPResponseData { .init(statusCode: 200, body: Data(json.utf8)) }

    @Test func regionalProviders() throws {
        for (host, path, field, currency) in [
            ("api.moonshot.cn", "/v1/users/me/balance", "available_balance", "CNY"),
            ("api.siliconflow.cn", "/v1/user/info", "totalBalance", "CNY"),
            ("api.siliconflow.com", "/v1/user/info", "totalBalance", "USD")
        ] {
            let base = "https://" + host + "/anthropic/v1"
            let config = BalanceConfig.suggested(base)
            let request = try config.request(.init(baseURL: base, apiKey: "fake"))
            #expect(request.url?.absoluteString == "https://" + host + path)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fake")
            let json = #"{"data":{"\#(field)":"32.10","balance":5}}"#
            #expect(try config.decode(response(json)) == [.init(value: 32.1, unit: currency)])
            #expect(throws: BalanceIssue.format) { try config.decode(response(#"{"data":{"balance":5}}"#)) }
            #expect(BalanceConfig.suggested("https://" + host + ".example.org").provider == .gateway)
            #expect(throws: BalanceIssue.origin) { try config.url(base: "https://example.org") }
        }
    }

    @Test func officialFormats() throws {
        let base = "https://api.deepseek.com/anthropic"
        let deep = BalanceConfig.suggested(base)
        let request = try deep.request(.init(baseURL: base, apiKey: "fake"))
        #expect(request.url?.absoluteString == "https://api.deepseek.com/user/balance")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fake")
        let balances = try deep.decode(response(#"{"balance_infos":[{"currency":"CNY","total_balance":"0.00"},{"currency":"USD","total_balance":"2.25"}]}"#))
        #expect(balances == [.init(value: 0, unit: "CNY"), .init(value: 2.25, unit: "USD")])
        let router = BalanceConfig.suggested("https://openrouter.ai/api")
        #expect(try router.decode(response(#"{"data":{"total_credits":2.3,"total_usage":2.4}}"#)) == [.init(value: -0.1, unit: "USD")])
        #expect(throws: BalanceIssue.origin) { try router.url(base: base) }
    }

    @Test func scopeAndErrors() throws {
        let base = "https://gateway.example:8443/v1"
        let key = RouteCredentials(baseURL: base, apiKey: "fake")
        let request = try custom.request(key)
        #expect(request.url?.absoluteString == "https://gateway.example:8443/api/balance")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "fake")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(throws: BalanceIssue.origin) { try custom.url(base: "http://gateway.example") }
        for path in ["//elsewhere", "/../abc", "/x?a", "https://elsewhere", "/%2e"] {
            #expect(throws: BalanceIssue.path) { try BalanceConfig(path: path, field: "a").url(base: base) }
        }
        #expect(throws: BalanceIssue.secret) { try BalanceConfig(path: "/fake", field: "a").request(key) }
        #expect(throws: BalanceIssue.field) { try BalanceConfig(path: "/ok", field: "a..b").url(base: base) }
        for code in [302, 401, 403, 500] {
            #expect(throws: BalanceIssue.status(code)) { try custom.decode(.init(statusCode: code, body: Data())) }
        }
        for value in ["true", "null", "\"12 USD\"", "\"NaN\""] {
            #expect(throws: BalanceIssue.format) { try custom.decode(response("{\"data\":[{\"balance\":\(value)}]}")) }
        }
    }

    @Test func routeLifecycle() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = try StudioPreview.makeModel(home: home)
        let route = vm.routes[0]
        try await vm.queryBalance(route, config: custom, client: BalanceStub())
        let saved = vm.balances[route.id]
        #expect(saved?.amounts == [.init(value: 42.75, unit: "CNY")])
        let json = try String(contentsOf: vm.storagePaths.settingsFileURL, encoding: .utf8)
        #expect(!json.contains("42.75") && !json.contains("\"preview\""))
        let reopened = ButlerViewModel(storagePaths: vm.storagePaths)
        #expect(reopened.balances.isEmpty)
        #expect(reopened.preferences.balanceConfigs[route.id] == custom)
        do {
            try await vm.queryBalance(route, config: custom, client: BalanceStub(status: 403))
            Issue.record("Expected 403")
        } catch { #expect(error as? BalanceIssue == .status(403)) }
        #expect(vm.balances[route.id]?.checked == saved?.checked)
        let pending = Task {
            try await vm.queryBalance(route, config: custom, client: BalanceStub(beforeReturn: {
                withUnsafeCurrentTask { $0?.cancel() }
            }))
        }
        do { try await pending.value; Issue.record("Expected cancellation") } catch is CancellationError {}
        #expect(vm.balances[route.id]?.checked == saved?.checked)
        do {
            try await vm.queryBalance(route, config: custom, client: BalanceStub(beforeReturn: {
                await MainActor.run { vm.resolvedRoutesByID[route.id] = nil }
            }))
            Issue.record("Expected route change")
        } catch { #expect(error as? BalanceIssue == .changed) }
        #expect(vm.balances.isEmpty)
        try vm.clearBalance(route.id)
        #expect(vm.preferences.balanceConfigs.isEmpty)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_BALANCE_CAPTURE"] != nil))
    func balanceCapture() async throws {
        configureVisualLanguage()
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_BALANCE_CAPTURE"])
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        _ = NSApplication.shared
        let vm = try StudioPreview.makeModel(home: home)
        let route = vm.routes[0]
        var preset = BalanceConfig.suggested(route.baseURL)
        preset.refreshMinutes = 30
        let client = GatewayStub(usage: #"{"mode":"unrestricted","balance":42.75,"unit":"USD"}"#)
        try await vm.queryBalance(route, config: preset, client: client)
        try vm.setBalanceAlert(.init(threshold: 10, unit: "USD", scope: .account), for: route.id)
        for style in PanelAppearance.allCases {
            let host = NSHostingView(rootView: BalanceSheet(owner: vm, route: route).panelTheme(style, system: .light))
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + style.rawValue + ".png"))
        }
    }
}

extension RouteBalanceTests {
    @Test func scheduledChecks() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = try StudioPreview.makeModel(home: home)
        let route = vm.routes[0]
        let blocked = BalanceStub(beforeReturn: { Issue.record("Unexpected request") })
        await vm.refreshBalance(route, client: blocked)
        try await vm.queryBalance(route, config: custom, client: BalanceStub())
        await vm.refreshBalance(route, client: blocked)
        var auto = custom
        auto.refreshMinutes = 30
        try await vm.queryBalance(route, config: auto, client: BalanceStub())
        let first = vm.balances[route.id]?.checked
        await vm.refreshBalance(route, client: BalanceStub(status: 403))
        #expect(vm.balanceFailures[route.id] == .status(403))
        #expect(vm.balances[route.id]?.checked == first)
        vm.manualBannedIDs.insert(route.id)
        await vm.refreshBalance(route, client: blocked)
        vm.manualBannedIDs.remove(route.id)
        let next = try StudioPreview.makeModel(home: home)
        #expect(next.preferences.balanceConfigs[route.id]?.interval == 30)
        next.enableBalanceScheduling(client: BalanceStub())
        defer { next.stopBalanceScheduling() }
        for _ in 0..<100 where next.balances[route.id] == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(next.balances.count == 1)
        #expect(next.balances[route.id]?.amounts.first?.value == 42.75)
        next.preferences.balanceConfigs[route.id]?.refreshOrigin = "https://other.example:443"
        await next.refreshBalance(route, client: blocked)
        try next.disableAutoBalance(route.id)
        await next.refreshBalance(route, client: blocked)
        #expect(next.preferences.balanceConfigs[route.id] == custom)
        #expect(ButlerViewModel(storagePaths: next.storagePaths).preferences.balanceConfigs[route.id] == custom)
    }

    @Test func turnOffDuringRefresh() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = try StudioPreview.makeModel(home: home)
        let route = vm.routes[0]
        var config = custom
        config.refreshMinutes = 15
        try await vm.queryBalance(route, config: config, client: BalanceStub())
        let first = vm.balances[route.id]?.checked
        await vm.refreshBalance(route, client: BalanceStub(beforeReturn: {
            await MainActor.run { try? vm.disableAutoBalance(route.id) }
        }))
        #expect(vm.preferences.balanceConfigs[route.id]?.interval == 0)
        #expect(vm.balances[route.id]?.checked == first)
        #expect(vm.balanceFailures.isEmpty)
    }
}

private struct GatewayStub: HTTPClient {
    var status: String?
    var usage: String
    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        #expect(request.url?.host == "route-1.example.org")
        #expect(request.httpMethod == "GET")
        if request.url?.path == "/api/status" {
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
            guard let status else { throw BalanceIssue.status(404) }
            return .init(statusCode: 200, body: Data(status.utf8))
        }
        #expect(request.url?.absoluteString == "https://route-1.example.org" + (status == nil ? "/v1/usage" : "/api/usage/token/"))
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer preview")
        return .init(statusCode: 200, body: Data(usage.utf8))
    }
}

extension RouteBalanceTests {
    @Test func gatewayDetection() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = try StudioPreview.makeModel(home: home)
        let route = vm.routes[0]
        let automatic = BalanceConfig.suggested(route.baseURL)
        #expect(automatic.provider == .gateway)
        let status = #"{"data":{"quota_per_unit":500000,"quota_display_type":"CNY","usd_exchange_rate":7}}"#
        let user = #"{"data":{"object":"token_usage","unlimited_quota":true,"user_quota":{"total_available":1500000}}}"#
        try await vm.queryBalance(route, config: automatic, client: GatewayStub(status: status, usage: user))
        #expect(vm.balances[route.id]?.amounts == [.init(value: 21, unit: "CNY")])
        #expect(vm.preferences.balanceConfigs[route.id]?.gateway == .newAPI)
        let limited = #"{"data":{"object":"token_usage","unlimited_quota":false,"total_available":250000}}"#
        try await vm.queryBalance(route, config: automatic, client: GatewayStub(status: status, usage: limited))
        #expect(vm.balances[route.id]?.amounts == [.init(value: 3.5, unit: "CNY", scope: .key)])
        let unlimited = #"{"data":{"object":"token_usage","unlimited_quota":true,"total_available":0}}"#
        do {
            try await vm.queryBalance(route, config: automatic, client: GatewayStub(status: status, usage: unlimited))
            Issue.record("Expected unavailable account balance")
        } catch { #expect(error as? BalanceIssue == .unlimited) }
        #expect(vm.balances[route.id]?.amounts.first?.value == 3.5)
        let wallet = #"{"mode":"unrestricted","balance":0,"unit":"USD"}"#
        try await vm.queryBalance(route, config: automatic, client: GatewayStub(usage: wallet))
        #expect(vm.preferences.balanceConfigs[route.id]?.gateway == .sub2API)
        #expect(vm.balances[route.id]?.amounts == [.init(value: 0, unit: "USD")])
        #expect(try automatic.decode(response(#"{"mode":"quota_limited","unit":"USD","remaining":2}"#)).first?.scope == .key)
        #expect(try automatic.decode(response(#"{"mode":"unrestricted","unit":"USD","subscription":{},"remaining":5}"#)).first?.scope == .plan)
        #expect(throws: BalanceIssue.unsupported) { try automatic.decode(response(#"{"balance":5}"#)) }
    }
}

extension RouteBalanceTests {
    @Test func thresholdInput() {
        #expect(BalanceAlert.parse(" 0.25 ") == 0.25)
        for text in ["", "0", "-1", "1e5", "NaN", "12 USD", "0.000000001"] {
            #expect(BalanceAlert.parse(text) == nil)
        }
    }

    @Test func notificationLifecycle() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let vm = try StudioPreview.makeModel(home: home)
        let route = vm.routes[0]
        let id = route.id
        var config = BalanceConfig.suggested(route.baseURL)
        config.refreshMinutes = 30
        let normal = GatewayStub(usage: #"{"mode":"unrestricted","balance":10,"unit":"USD"}"#)
        let low = GatewayStub(usage: #"{"mode":"unrestricted","balance":9,"unit":"USD"}"#)
        let key = GatewayStub(usage: #"{"mode":"quota_limited","remaining":1,"unit":"USD"}"#)
        let other = GatewayStub(usage: #"{"mode":"unrestricted","balance":1,"unit":"CNY"}"#)
        var count = 0
        vm.sendBalanceAlert = { _, _ in count += 1 }
        try await vm.queryBalance(route, config: config, client: normal)
        let rule = BalanceAlert(threshold: 10, unit: "USD", scope: .account)
        try vm.setBalanceAlert(rule, for: id)
        for client in [normal, key, other] { await vm.refreshBalance(route, client: client) }
        #expect(count == 0)
        #expect(vm.alertWarning(id) != nil)
        await vm.refreshBalance(route, client: low)
        try vm.setBalanceAlert(rule, for: id)
        await vm.refreshBalance(route, client: low)
        #expect(count == 1)
        let reopened = try StudioPreview.makeModel(home: home)
        reopened.sendBalanceAlert = { _, _ in count += 1 }
        await reopened.refreshBalance(route, client: low)
        #expect(count == 1)
        await reopened.refreshBalance(route, client: normal)
        #expect(reopened.alertWarning(id) == nil)
        reopened.sendBalanceAlert = { _, _ in throw BalanceNotifications.AlertError.denied }
        await reopened.refreshBalance(route, client: low)
        #expect(reopened.preferences.balanceAlerts[id]?.notified == false)
        #expect(reopened.balanceFailures.isEmpty)
        reopened.sendBalanceAlert = { _, _ in count += 1 }
        await reopened.refreshBalance(route, client: low)
        #expect(count == 2)
        try reopened.clearBalance(id)
        #expect(reopened.preferences.balanceAlerts[id] == nil)
    }
}
