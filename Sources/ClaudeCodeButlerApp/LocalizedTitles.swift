import Foundation
import ButlerCore

func localizedTitle(_ value: String) -> String {
    switch value {
    case "山色": L(value, "Hills")
    case "浅色": L(value, "Light")
    case "深色": L(value, "Dark")
    case "账户与订阅": L(value, "Account & Plan")
    case "新建会话": L(value, "New Session")
    case "材质工坊": L(value, "Theme Studio")
    case "应用图标": L(value, "App Icon")
    case "显示位置": L(value, "App Location")
    case "通用": L(value, "General")
    case "关于": L(value, "About")
    case "未知": L(value, "Unknown")
    case "正常使用": L(value, "Normal")
    case "接近上限": L(value, "Near limit")
    case "窗口已用完": L(value, "Exhausted")
    case "主面板": L(value, "Dashboard")
    case "设置": L(value, "Settings")
    case "模型选择": L(value, "Model picker")
    case "线路右键菜单": L(value, "Route menu")
    case "桌面操作确认": L(value, "Desktop confirmation")
    default: value
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    static func dateTimeStyle(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> Date.FormatStyle {
        Date.FormatStyle(date: date, time: time, locale: Locale(identifier: L("zh_CN", "en_US")))
    }
}

extension RouteCheck {
    var statusLine: String {
        let status = reason == "可用" ? L("模型列表可达", "Model list reachable") : routeMessage(reason)
        return status + (milliseconds.map { " · \($0) ms" } ?? "")
    }

    var datedStatus: String {
        statusLine + " · " + date.formatted(.dateTimeStyle(date: .abbreviated, time: .shortened))
    }
}

extension RouteEntry {
    var checkSummary: String {
        check?.datedStatus ?? L("暂无延迟记录，点击「校验」更新", "Click Check to measure latency")
    }

    var balanceHint: String {
        let provider = BalanceConfig.suggested(baseURL).provider
        let name = provider == .custom ? "" : provider.title + " · "
        return name + L("右键查询余额", "Right-click to check balance")
    }
}
