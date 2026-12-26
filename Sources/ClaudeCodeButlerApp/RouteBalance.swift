import Foundation
import CoreFoundation
import ButlerCore

struct BalanceConfig: Codable, Equatable, Sendable {
    enum Provider: String, Codable, Sendable { case deepSeek, openRouter, moonshot, siliconCN, siliconGlobal, gateway, custom

        var title: String {
            switch self {
            case .deepSeek: "DeepSeek"
            case .openRouter: "OpenRouter"
            case .moonshot: "Moonshot"
            case .siliconCN: L("硅基流动", "SiliconFlow CN")
            case .siliconGlobal: "SiliconFlow"
            case .gateway: L("自动识别", "Automatic")
            case .custom: L("自定义", "Custom")
            }
        }
    }
    enum Auth: String, Codable, Sendable { case bearer, apiKey }
    enum Gateway: String, Codable, Sendable { case newAPI = "New API", sub2API = "Sub2API" }
    var gateway: Gateway?
    var provider: Provider = .custom
    var path = ""
    var field = ""
    var currency = "USD"
    var auth: Auth = .bearer
    var refreshMinutes: Int?
    var refreshOrigin: String?

    var interval: Int {
        guard let refreshMinutes, [15, 30, 60].contains(refreshMinutes) else { return 0 }
        return refreshMinutes
    }

    func origin(_ base: String) throws -> String {
        let endpoint = try url(base: base)
        return "https://" + (endpoint.host ?? "") + ":" + String(endpoint.port ?? 443)
    }

    static func suggested(_ base: String) -> Self {
        switch URLComponents(string: base)?.host?.lowercased() {
        case "api.deepseek.com": Self(provider: .deepSeek)
        case "openrouter.ai": Self(provider: .openRouter)
        case "api.moonshot.cn": Self(provider: .moonshot)
        case "api.siliconflow.cn": Self(provider: .siliconCN)
        case "api.siliconflow.com": Self(provider: .siliconGlobal)
        default: Self(provider: .gateway)
        }
    }

    var endpoint: String {
        switch provider {
        case .deepSeek: "/user/balance"
        case .openRouter: "/api/v1/credits"
        case .moonshot: "/v1/users/me/balance"
        case .siliconCN, .siliconGlobal: "/v1/user/info"
        case .gateway: gateway == .newAPI ? "/api/usage/token/" : "/v1/usage"
        case .custom: path
        }
    }

    func url(base: String) throws -> URL {
        guard var parts = URLComponents(string: base), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil else { throw BalanceIssue.origin }
        if provider != .custom, Self.suggested(base).provider != provider { throw BalanceIssue.origin }
        guard endpoint.count <= 200,
              endpoint.range(of: #"^/[a-zA-Z0-9_.-]+(/[a-zA-Z0-9_.-]+)*/?$"#, options: .regularExpression) != nil,
              !endpoint.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { throw BalanceIssue.path }
        if provider == .custom {
            guard field.count <= 128,
                  field.range(of: #"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*$"#, options: .regularExpression) != nil,
                  ["USD","CNY","EUR","credits"].contains(currency) else { throw BalanceIssue.field }
        }
        parts.path = endpoint
        guard let url = parts.url, url.host == host else { throw BalanceIssue.origin }
        return url
    }

    func request(_ credentials: RouteCredentials) throws -> URLRequest {
        let key = credentials.primarySecret
        guard !key.isEmpty, !key.contains(where: { $0.isWhitespace || $0.isNewline }) else { throw BalanceIssue.key }
        guard ![path, field].contains(where: { $0.contains(key) || $0.lowercased().contains("sk-") }) else { throw BalanceIssue.secret }
        var request = URLRequest(url: try url(base: credentials.baseURL), timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if provider == .custom && auth == .apiKey {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
        } else {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static func number(_ value: Any?) throws -> Decimal {
        let text: String
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { text = n.stringValue }
        else if let s = value as? String { text = s.trimmingCharacters(in: .whitespacesAndNewlines) }
        else { throw BalanceIssue.format }
        guard text.count <= 48,
              text.range(of: #"^-?[0-9]+(\.[0-9]+)?([Ee][+-]?[0-9]+)?$"#, options: .regularExpression) != nil,
              let amount = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              !amount.isNaN else { throw BalanceIssue.format }
        return amount
    }

    struct QuotaScale {
        let divisor: Decimal
        let rate: Decimal
        let unit: String
    }

    // New API publishes its unit scale without authentication. Never infer a dollar rate.
    func detectScale(base: String, client: any HTTPClient) async throws -> QuotaScale? {
        var parts = URLComponents(url: try url(base: base), resolvingAgainstBaseURL: false)
        parts?.path = "/api/status"
        guard let url = parts?.url else { throw BalanceIssue.origin }
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let response: HTTPResponseData
        do { response = try await client.send(request) }
        catch BalanceIssue.status(404), BalanceIssue.status(405) { return nil }
        if [404, 405].contains(response.statusCode) { return nil }
        guard (200..<300).contains(response.statusCode) else { throw BalanceIssue.status(response.statusCode) }
        guard response.body.count <= BalanceTransport.limit,
              let root = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
              let data = root["data"] as? [String: Any], data["quota_per_unit"] != nil else { return nil }
        let divisor = try Self.number(data["quota_per_unit"])
        guard divisor > 0 else { throw BalanceIssue.unsupported }
        switch data["quota_display_type"] as? String {
        case "USD": return .init(divisor: divisor, rate: 1, unit: "USD")
        case "CNY":
            let rate = try Self.number(data["usd_exchange_rate"])
            guard rate > 0 else { throw BalanceIssue.unsupported }
            return .init(divisor: divisor, rate: rate, unit: "CNY")
        case "TOKENS": return .init(divisor: 1, rate: 1, unit: "tokens")
        default: return .init(divisor: 1, rate: 1, unit: "credits")
        }
    }

    func decode(_ response: HTTPResponseData, scale: QuotaScale? = nil) throws -> [BalanceAmount] {
        guard (200..<300).contains(response.statusCode) else { throw BalanceIssue.status(response.statusCode) }
        guard response.body.count <= BalanceTransport.limit,
              let root = try? JSONSerialization.jsonObject(with: response.body) else { throw BalanceIssue.format }
        let number = Self.number
        let object = root as? [String: Any]
        switch provider {
        case .deepSeek:
            guard let entries = object?["balance_infos"] as? [[String: Any]], (1...4).contains(entries.count) else { throw BalanceIssue.format }
            return try entries.map { entry in
                guard let unit = entry["currency"] as? String, ["USD","CNY"].contains(unit) else { throw BalanceIssue.format }
                return BalanceAmount(value: try number(entry["total_balance"]), unit: unit)
            }
        case .openRouter:
            guard let data = object?["data"] as? [String: Any] else { throw BalanceIssue.format }
            let remaining = try number(data["total_credits"]) - number(data["total_usage"])
            guard !remaining.isNaN else { throw BalanceIssue.format }
            return [.init(value: remaining, unit: "USD")]
        case .moonshot, .siliconCN, .siliconGlobal:
            guard let data = object?["data"] as? [String: Any] else { throw BalanceIssue.format }
            let key = provider == .moonshot ? "available_balance" : "totalBalance"
            return [.init(value: try number(data[key]), unit: provider == .siliconGlobal ? "USD" : "CNY")]
        case .gateway:
            guard let object else { throw BalanceIssue.unsupported }
            if gateway == .newAPI {
                guard let scale, let data = object["data"] as? [String: Any],
                      data["object"] as? String == "token_usage" else { throw BalanceIssue.unsupported }
                let account = data["user_quota"] as? [String: Any]
                if account == nil {
                    guard let unlimited = data["unlimited_quota"] as? Bool else { throw BalanceIssue.unsupported }
                    if unlimited { throw BalanceIssue.unlimited }
                }
                let value = try number((account ?? data)["total_available"]) / scale.divisor * scale.rate
                guard !value.isNaN else { throw BalanceIssue.format }
                return [.init(value: value, unit: scale.unit, scope: account == nil ? .key : .account)]
            }
            guard let unit = object["unit"] as? String, ["USD", "CNY", "EUR"].contains(unit) else { throw BalanceIssue.unsupported }
            switch object["mode"] as? String {
            case "quota_limited":
                return [.init(value: try number(object["remaining"]), unit: unit, scope: .key)]
            case "unrestricted":
                if let balance = object["balance"] {
                    return [.init(value: try number(balance), unit: unit, scope: .account)]
                }
                guard object["subscription"] != nil else { throw BalanceIssue.unsupported }
                return [.init(value: try number(object["remaining"]), unit: unit, scope: .plan)]
            default: throw BalanceIssue.unsupported
            }
        case .custom:
            var item: Any = root
            for part in field.components(separatedBy: ".") {
                if let dict = item as? [String: Any], let next = dict[part] { item = next }
                else if let list = item as? [Any], let index = Int(part), list.indices.contains(index) { item = list[index] }
                else { throw BalanceIssue.format }
            }
            return [.init(value: try number(item), unit: currency)]
        }
    }
}

struct BalanceAmount: Equatable, Sendable {
    let value: Decimal
    let unit: String
    enum Scope: String, Codable, Sendable { case account, key, plan }
    var scope: Scope = .account
    var label: String {
        let digits = value.formatted(.number.precision(.fractionLength(2...8)))
        let prefix = switch scope {
        case .account: ""
        case .key: L("密钥剩余 ", "Key remaining ")
        case .plan: L("套餐剩余 ", "Plan remaining ")
        }
        return prefix + digits + " " + (unit == "credits" ? L("点数", "credits") : unit)
    }
}

struct BalanceSnapshot: Equatable, Sendable {
    let amounts: [BalanceAmount]
    let checked: Date
    var label: String { amounts.map(\.label).joined(separator: " · ") }
    var summary: String {
        let time = checked.formatted(.dateTimeStyle(date: .abbreviated, time: .shortened))
        return L("上次余额 ", "Last balance ") + label + " · " + time
    }
}

enum BalanceIssue: LocalizedError, Equatable {
    case unsupported, unlimited, secret, save, origin, path, field, key, format, network, changed, status(Int)
    var errorDescription: String? {
        switch self {
        case .unsupported: L("未识别到支持的余额接口，请到站点控制台查看。", "No supported balance response. Check the provider console.")
        case .unlimited: L("密钥不限额，站点未开放账户余额查询。", "Unlimited key. The site does not expose the account balance.")
        case .secret: L("请勿在路径或字段中填写密钥。", "Keep keys out of paths and fields.")
        case .save: L("无法保存查询设置。", "Could not save balance settings.")
        case .origin: L("仅支持当前线路的 HTTPS 服务地址。", "Use this route’s HTTPS origin.")
        case .path: L("请填写以 / 开头的路径，不含域名或参数。", "Use a path starting with /, without a host or query.")
        case .field: L("请填写余额字段，如 data.balance。", "Enter a balance field such as data.balance.")
        case .key: L("线路密钥不可用。", "Route key unavailable.")
        case .format: L("未读到有效余额，请确认接口和字段。", "No valid balance. Check the endpoint and field.")
        case .network: L("查询失败，请检查网络后重试。", "Request failed. Check your connection and retry.")
        case .changed: L("线路已变化，请重新打开。", "Route changed. Reopen this window.")
        case .status(401), .status(403): L("此密钥无余额查询权限，请到服务商控制台查看。", "This key lacks access. Check the provider console.")
        case .status(300..<400): L("已阻止跳转，请确认接口路径。", "Redirect blocked. Check the endpoint path.")
        case .status(let code): L("查询失败", "Request failed") + " (HTTP \(code))"
        }
    }
}

/// Do not carry route credentials through redirects or share cookies with other requests.
final class BalanceTransport: NSObject, URLSessionTaskDelegate, HTTPClient {
    static let limit = 128 * 1024

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw BalanceIssue.format }
        guard (200..<300).contains(http.statusCode) else { throw BalanceIssue.status(http.statusCode) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.limit else { throw BalanceIssue.format }
            data.append(byte)
        }
        return .init(statusCode: http.statusCode, body: data)
    }
}
