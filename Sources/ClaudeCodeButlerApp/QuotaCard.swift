import SwiftUI
import ButlerCore
import ButlerDesignSystem

enum QuotaDisplay: String, Codable, CaseIterable {
    case remaining, used
    var title: String { self == .remaining ? L("剩余", "Remaining") : L("已用", "Used") }
    func value(used: Int) -> Int {
        let bounded = min(100, max(0, used))
        return self == .remaining ? 100 - bounded : bounded
    }
}

/// Only these two fields from Claude Code's status-line input are cached.
struct QuotaSnapshot: Codable, Equatable {
    struct Window: Codable, Equatable {
        let used_percentage: Double
        let resets_at: TimeInterval

        func valid(at now: Date) -> Bool {
            (0...100).contains(used_percentage) && resets_at > now.timeIntervalSince1970
        }
    }
    let five_hour: Window?
    let seven_day: Window?
    private struct Input: Decodable { let rate_limits: QuotaSnapshot? }

    static func record(_ input: Data, paths: StoragePaths) throws {
        let limits = try JSONDecoder().decode(Input.self, from: input).rate_limits
        let cache = limits ?? QuotaSnapshot(five_hour: nil, seven_day: nil)
        try FileManager.default.createDirectory(at: paths.cachesDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(cache).write(to: location(paths), options: .atomic)
    }

    static func location(_ paths: StoragePaths) -> URL {
        paths.cachesDirectory.appendingPathComponent("claude-status-quota.json")
    }

    static func read(_ paths: StoragePaths, now: Date = .now) -> Self? {
        let file = location(paths)
        guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              (0..<900).contains(now.timeIntervalSince(date)),
              let data = try? Data(contentsOf: file),
              let snapshot = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        let hours = snapshot.five_hour.flatMap { $0.valid(at: now) ? $0 : nil }
        let week = snapshot.seven_day.flatMap { $0.valid(at: now) ? $0 : nil }
        return hours == nil && week == nil ? nil : .init(five_hour: hours, seven_day: week)
    }
}

struct QuotaMeter: View {
    let name: String
    let used: Int
    let reset: String
    let mode: QuotaDisplay
    var compact = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.panelPalette) private var theme

    var body: some View {
        let percent = mode.value(used: used)
        let light = scheme == .light
        let safe = theme.terracotta
        let low = light ? Color(red: 0.64, green: 0.30, blue: 0.02) : .orange
        let tint = used >= 100 ? (light ? Color.red : .pink) : used >= 80 ? low : safe
        let ink = compact ? theme.primaryText : Color.primary
        let shape = RoundedRectangle(cornerRadius: compact && [.graphite,.platinum].contains(theme.appearance) ? 1 : 4)
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack {
                Text(name).font(.callout.weight(.medium)).foregroundStyle(ink)
                Spacer(minLength: 2)
                Text("\(mode.title) \(percent)%").font(.callout.bold()).monospacedDigit().foregroundStyle(used >= 80 ? tint : ink)
            }
            GeometryReader { area in
                shape.fill(ink.opacity(0.14)).overlay(alignment: .leading) {
                    shape.fill(tint).frame(width: area.size.width * CGFloat(percent) / 100)
                }
            }.frame(height: 6)
            Text(reset).font(.caption).foregroundStyle(ink.opacity(0.78)).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct DashboardQuotaCard: View {
    let model: ButlerViewModel
    @Environment(\.panelPalette) private var theme
    private var sample: Bool { model.showQuotaExample }
    @State private var snapshot: QuotaSnapshot?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.50percent").foregroundStyle(theme.terracotta)
                Text(L("Claude Code 额度", "Claude Code quota")).font(.system(size: 12, weight: .semibold))
                if sample {
                    Text(L("模拟数据", "Sample")).font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(theme.primaryText.opacity(0.12), in: Capsule())
                } else if snapshot == nil {
                    Text(L("暂无数据", "No data")).font(.caption).foregroundStyle(theme.secondaryText)
                } else {
                    Text(L("状态栏快照", "Status line")).font(.caption).foregroundStyle(theme.secondaryText)
                }
                Spacer()
                if sample || snapshot != nil {
                    Button {
                        do { try model.setQuota(mode: model.preferences.quotaDisplay == .remaining ? .used : .remaining) }
                        catch { failed = true }
                    } label: {
                        Label(model.preferences.quotaDisplay.title, systemImage: "arrow.left.arrow.right")
                            .font(.caption).padding(.horizontal, 7).frame(height: 23)
                    }.buttonStyle(ButlerGlassActionStyle()).help(L("切换剩余量和已用量", "Toggle remaining and used quota"))
                }
                if sample || snapshot == nil {
                    Button { model.showQuotaExample.toggle() } label: {
                        Text(sample ? L("关闭示例", "Hide sample") : L("查看示例", "Show sample")).font(.caption).padding(.horizontal, 9).frame(height: 23)
                    }.buttonStyle(ButlerGlassActionStyle())
                }
            }
            if sample || snapshot != nil {
                HStack(spacing: 18) {
                    if sample {
                        let values = SubscriptionPreview.Scenario.normal.percentages
                        meter(L("5 小时窗口", "5-hour window"), values.0, L("2 小时 18 分钟后重置", "Resets in 2h 18m"))
                        meter(L("本周全部模型", "Weekly · All models"), values.1, L("周五 09:00 重置", "Resets Fri 09:00"))
                    } else {
                        if let w = snapshot?.five_hour { meter(L("5 小时窗口", "5-hour window"), Int(w.used_percentage.rounded()), reset(w)) }
                        if let w = snapshot?.seven_day { meter(L("本周全部模型", "Weekly · All models"), Int(w.used_percentage.rounded()), reset(w)) }
                    }
                }
            }
        }
        .foregroundStyle(theme.primaryText)
        .butlerCrystalCard(theme, tint: theme.trendTint)
        .alert(L("额度显示方式未保存", "Could not save quota display"), isPresented: $failed) { Button(L("好", "OK"), role: .cancel) {} }
        .task(id: model.dashboardReady) {
            guard model.dashboardReady else { return }
            while !Task.isCancelled {
                let paths = model.storagePaths
                let latest = await Task.detached(priority: .utility) {
                    QuotaSnapshot.read(paths)
                }.value
                guard !Task.isCancelled else { return }
                if snapshot != latest { snapshot = latest }
                if snapshot != nil { model.showQuotaExample = false }
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
    }

    private func meter(_ name: String, _ used: Int, _ reset: String) -> some View {
        QuotaMeter(name: name, used: used, reset: reset, mode: model.preferences.quotaDisplay, compact: true)
            .frame(maxWidth: .infinity)
    }

    private func reset(_ window: QuotaSnapshot.Window) -> String {
        let date = Date(timeIntervalSince1970: window.resets_at)
            .formatted(.dateTimeStyle(date: .abbreviated, time: .shortened))
        return L("\(date) 重置", "Resets \(date)")
    }
}
