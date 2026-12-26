import Foundation
import Observation
import Synchronization

public enum LanguageChoice: String, Sendable, CaseIterable {
    case system, chinese = "zh-Hans", english = "en"

    public func usesEnglish(_ languages: [String] = Locale.preferredLanguages) -> Bool {
        switch self {
        case .english: true
        case .chinese: false
        case .system: !(languages.first?.lowercased().hasPrefix("zh") ?? true)
        }
    }
}

public final class AppLanguage: Observable, Sendable {
    public static let shared = AppLanguage()
    private let registrar = ObservationRegistrar()
    private let storage = Mutex(LanguageChoice.chinese)
    private let key = "butler.interfaceLanguage"

    public var choice: LanguageChoice {
        registrar.access(self, keyPath: \.choice)
        return storage.withLock { $0 }
    }

    public var english: Bool { choice.usesEnglish() }

    @MainActor public func load(from defaults: UserDefaults = .standard) {
        let next = LanguageChoice(rawValue: defaults.string(forKey: key) ?? "") ?? .system
        registrar.withMutation(of: self, keyPath: \.choice) {
            storage.withLock { $0 = next }
        }
    }

    @MainActor public func select(_ next: LanguageChoice, defaults: UserDefaults = .standard) {
        defaults.set(next.rawValue, forKey: key)
        load(from: defaults)
    }
}

public func L(_ chinese: String, _ english: String) -> String {
    AppLanguage.shared.english ? english : chinese
}

// Keep stored probe results and provider matching independent of the UI language.
public func routeMessage(_ value: String) -> String {
    guard AppLanguage.shared.english else { return value }
    switch value {
    case "令牌无效(401)": return "Invalid token (401)"
    case "余额不足(402)": return "Insufficient balance (402)"
    case "官方 claude": return "Official Claude"
    case "需官方 CLI": return "Official CLI required"
    case "额度欠费(403)": return "Payment due (403)"
    case "无有效订阅(403)": return "No active subscription (403)"
    case "分组": return "Group"
    case "支持": return "Supported"
    case "不支持该模型(403)": return "Unsupported model (403)"
    case "权限不足(403)": return "Access denied (403)"
    case "官方客户端": return "Official client"
    case "claude 客户端": return "Claude client"
    case "不支持该模型(400)": return "Unsupported model (400)"
    case "额度不足(429)": return "Quota exceeded (429)"
    case "限流繁忙(429)": return "Rate limited (429)"
    case "繁忙": return "Busy"
    case "渠道繁忙(503)": return "Channel busy (503)"
    case "无可用渠道(503)": return "No channel (503)"
    case "缺少地址或密钥": return "Missing URL or key"
    case "接口地址无效": return "Invalid endpoint"
    case "接口返回网页(已失效)": return "Endpoint returned HTML (expired)"
    case "可用": return "Available"
    case "无可用渠道(模型列表为空)": return "No channels (empty model list)"
    case "网络未连接": return "No internet connection"
    case "域名解析失败": return "DNS lookup failed"
    case "无法连接服务器": return "Cannot connect to server"
    case "TLS 安全连接失败": return "TLS connection failed"
    case "连接超时": return "Connection timed out"
    case "连接失败": return "Connection failed"
    case "欠费": return "Payment due"
    case "订阅": return "Subscription"
    case "令牌": return "Token"
    case "余额": return "Balance"
    case "下线": return "Offline"
    case "未在模型列表中": return "Model not listed"
    case "无匹配可用模型": return "No compatible model"
    case "缺少配置": return "Missing configuration"
    case "接口返回网页": return "Endpoint returned HTML"
    case "接口已下线": return "Endpoint offline"
    case "接口不可用(404)": return "Endpoint unavailable (404)"
    case "接口不可用(405)": return "Endpoint unavailable (405)"
    case "暂不支持 1M": return "1M unavailable"
    case "无可用模型": return "No models available"
    case "不可用": return "Unavailable"
    case "返回异常网页": return "Unexpected HTML"
    case "响应格式异常": return "Invalid response format"
    case "接口返回错误": return "Endpoint error"
    case "请求超时": return "Request timed out"
    case "请求异常": return "Request failed"
    case "不可达": return "Unreachable"
    default: break
    }
    if value.hasPrefix("接口不可用("), value.hasSuffix(")") {
        return "Endpoint unavailable (" + routeMessage(String(value.dropFirst(6).dropLast())) + ")"
    }
    if value.hasPrefix("服务异常("), value.hasSuffix(")") {
        return "Service error (" + routeMessage(String(value.dropFirst(5).dropLast())) + ")"
    }
    if value.hasPrefix("接口已下线("), value.hasSuffix(")") {
        return "Endpoint offline (" + routeMessage(String(value.dropFirst(6).dropLast())) + ")"
    }
    if value.hasPrefix("连接失败("), value.hasSuffix(")") {
        return "Connection failed (" + routeMessage(String(value.dropFirst(5).dropLast())) + ")"
    }
    if value.hasPrefix("暂不支持 1M("), value.hasSuffix(")") {
        return "1M unavailable (" + routeMessage(String(value.dropFirst(8).dropLast())) + ")"
    }
    return value
}
