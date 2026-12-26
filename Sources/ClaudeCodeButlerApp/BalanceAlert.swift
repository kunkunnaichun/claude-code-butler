import ButlerCore
import SwiftUI
import UserNotifications

struct BalanceAlert: Codable, Equatable, Sendable {
    let threshold: Decimal
    let unit: String
    let scope: BalanceAmount.Scope
    var notified = false

    static func parse(_ raw: String) -> Decimal? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard text.range(of: #"^[0-9]{1,12}(\.[0-9]{1,8})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              value > 0 else { return nil }
        return value
    }

    func matches(_ amount: BalanceAmount) -> Bool {
        unit == amount.unit && scope == amount.scope
    }

    var label: String {
        let amount = BalanceAmount(value: threshold, unit: unit)
        let prefix = switch scope {
        case .account: L("低于 ", "Below ")
        case .key: L("密钥剩余低于 ", "Key below ")
        case .plan: L("套餐剩余低于 ", "Plan below ")
        }
        return prefix + amount.label
    }
}

final class BalanceNotifications: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    @MainActor static func authorize() async -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) == true
    }

    @MainActor static func post(_ route: RouteEntry, _ rule: BalanceAlert) async throws {
        guard Bundle.main.bundleURL.pathExtension == "app" else { throw AlertError.denied }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else { throw AlertError.denied }
        try Task.checkCancellation()
        let content = UNMutableNotificationContent()
        content.title = L("线路余额提醒", "Low route balance")
        content.body = route.name + " · " + rule.label
        try await center.add(UNNotificationRequest(identifier: "balance." + route.id, content: content, trigger: nil))
    }

    enum AlertError: Error { case denied }
}

struct BalanceAlertRow: View {
    let owner: ButlerViewModel
    let route: RouteEntry
    let amounts: [BalanceAmount]
    @State private var editing = false
    @State private var text = ""
    @State private var index = 0
    @State private var error: String?
    @State private var saving = false
    @State private var permissionTask: Task<Void, Never>?

    private var rule: BalanceAlert? { owner.preferences.balanceAlerts[route.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(editing ? L("低于", "Below") : L("低余额提醒", "Low balance alert"), systemImage: "bell")
                Spacer()
                if editing, !amounts.isEmpty {
                    if rule != nil {
                        Button {
                            do { try owner.setBalanceAlert(nil, for: route.id); editing = false; error = nil }
                            catch { self.error = L("无法保存设置", "Could not save settings") }
                        } label: {
                            Image(systemName: "bell.slash")
                        }.buttonStyle(.plain).foregroundStyle(.secondary)
                            .accessibilityLabel(L("停用提醒", "Disable alert")).help(L("停用提醒", "Disable alert"))
                    }
                    Group {
                        TextField(L("阈值", "Limit"), text: $text)
                            .textFieldStyle(.roundedBorder).frame(width: 78)
                        if amounts.count > 1 {
                            Picker("", selection: $index) {
                                ForEach(amounts.indices, id: \.self) { i in Text(amounts[i].unit).tag(i) }
                            }.labelsHidden().fixedSize()
                        } else {
                            Text(amounts[0].unit)
                        }
                        Button(L("取消", "Cancel")) { editing = false; error = nil }
                        Button(L("保存", "Save")) { save() }
                            .disabled(BalanceAlert.parse(text) == nil || !amounts.indices.contains(index))
                    }.controlSize(.small)
                } else {
                    if amounts.isEmpty && rule != nil {
                        Button(L("停用", "Disable")) {
                            do { try owner.setBalanceAlert(nil, for: route.id); error = nil }
                            catch { self.error = L("无法保存设置", "Could not save settings") }
                        }.controlSize(.small)
                    } else {
                        Button(rule?.label ?? L("设置", "Set up")) {
                            text = rule.map { String(describing: $0.threshold) } ?? ""
                            index = amounts.firstIndex { rule?.matches($0) == true } ?? 0
                            editing = true
                            error = nil
                        }.controlSize(.small).disabled(amounts.isEmpty)
                    }
                }
            }.disabled(saving || !owner.dashboardReady)
            .help(L("每次查询时检查，余额恢复前仅提醒一次", "Checked on refresh. One notification until recovery."))
            if editing, amounts.indices.contains(index) {
                let amount = amounts[index]
                let limit = BalanceAlert.parse(text).map {
                    BalanceAlert(threshold: $0, unit: amount.unit, scope: amount.scope).label
                }
                BalanceNoticePreview(route: route.name, limit: limit, icon: owner.preferences.iconChoice)
            }
            if let message = error ?? owner.alertWarning(route.id) {
                Text(message).font(.caption).foregroundStyle(.secondary)
            } else if editing && owner.preferences.balanceConfigs[route.id]?.interval == 0 {
                Text(L("仅在手动刷新时检查", "Checked on manual refresh only")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onDisappear { permissionTask?.cancel() }
    }

    private func save() {
        guard let threshold = BalanceAlert.parse(text), amounts.indices.contains(index) else { return }
        let amount = amounts[index]
        let next = BalanceAlert(threshold: threshold, unit: amount.unit, scope: amount.scope)
        saving = true
        permissionTask = Task {
            defer { saving = false; permissionTask = nil }
            guard await BalanceNotifications.authorize() else {
                error = L("请在系统设置 → 通知中允许管家发送通知。", "Allow notifications for Butler in System Settings.")
                return
            }
            guard !Task.isCancelled else { return }
            do {
                try owner.setBalanceAlert(next, for: route.id)
                editing = false
                error = nil
            } catch { self.error = L("无法保存设置", "Could not save settings") }
        }
    }
}
