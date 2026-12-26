import SwiftUI
import ButlerCore
import ButlerDesignSystem

struct UsagePricing: Codable, Sendable, Equatable {
    // Keep blank rates distinct from a provider's explicit zero rate.
    struct Rates: Codable, Sendable, Equatable {
        var input = ""
        var output = ""
        var read = ""
        var write = ""
        var hour: String?

        static func number(_ text: String) -> Double? {
            let raw = text.trimmingCharacters(in: .whitespaces)
            guard raw.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
                  let value = Double(raw), value.isFinite, value <= 1e12 else { return nil }
            return value
        }

        var valid: Bool {
            [input, output, read, write, hour ?? ""].allSatisfy { $0.isEmpty || Self.number($0) != nil }
        }

        func resolved(over base: Rates) -> Rates {
            Rates(input: input.isEmpty ? base.input : input,
                  output: output.isEmpty ? base.output : output,
                  read: read.isEmpty ? base.read : read,
                  write: write.isEmpty ? base.write : write,
                  hour: (hour ?? "").isEmpty ? (write.isEmpty ? base.hour : write) : hour)
        }
    }

    var currency = "USD"
    var models: [String: Rates] = [:]
    var multiplier: String?

    static func lookup(_ model: String) -> Rates? {
        var key = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = offline[key] { return exact }
        key = String(key.split(separator: "/").last ?? "")
        if key.hasSuffix("[1m]") { key.removeLast(4) }
        if key.hasSuffix("-latest"), offline[key] == nil { key.removeLast(7) }
        key = key.replacingOccurrences(of: ".", with: "-").replacingOccurrences(of: "@", with: "-")
        for prefix in ["us-anthropic-", "eu-anthropic-", "global-anthropic-", "anthropic-"] where key.hasPrefix(prefix) {
            key.removeFirst(prefix.count)
            break
        }
        if key.hasSuffix("-v1:0") { key.removeLast(5) }
        if let exact = offline[key] { return exact }
        if let date = key.range(of: #"-[0-9]{4}-?[0-9]{2}-?[0-9]{2}$"#, options: .regularExpression) {
            key.removeSubrange(date)
        }
        if ["sonnet-", "opus-", "haiku-", "fable-"].contains(where: key.hasPrefix) { key = "claude-" + key }
        return offline[key]
    }

    func defaults(_ key: String) -> Rates {
        currency == "USD" ? Self.lookup(key) ?? Rates() : Rates()
    }

    var factor: Double? { Rates.number(multiplier ?? "1") }

    func cost(_ key: String, _ totals: ClaudeUsageSnapshot.Totals) -> Double? {
        let manual = models[key] ?? Rates()
        let automatic = currency == "USD" && manual == Rates()
        let log = totals.recorded
        if automatic, log.calls > 0, log.calls == totals.calls { return log.usd }
        if !automatic && log.withoutTokens > 0 { return nil }
        let rates = manual.resolved(over: defaults(key))
        let hour = totals.hourWrite - (automatic ? log.hour : 0)
        let parts = [(totals.input - (automatic ? log.input : 0), rates.input),
                     (totals.output - (automatic ? log.output : 0), rates.output),
                     (totals.cacheRead - (automatic ? log.read : 0), rates.read),
                     (totals.cacheWrite - (automatic ? log.write : 0) - hour, rates.write),
                     (hour, rates.hour ?? "")]
        var amount = 0.0
        for (count, text) in parts where count > 0 {
            guard let rate = Rates.number(text) else { return nil }
            amount += Double(count) * rate
        }
        guard let factor else { return nil }
        return (automatic ? log.usd : 0) + amount / 1_000_000 * factor
    }

    func estimate(_ days: [ClaudeUsageSnapshot.Day]) -> Double? {
        var sum = 0.0
        var found = false
        for day in days where day.totals.tokens > 0 || day.totals.recorded.calls > 0 {
            guard !day.models.isEmpty else { return nil }
            for (key, totals) in day.models {
                guard let value = cost(key, totals) else { return nil }
                sum += value
                found = true
            }
        }
        return found ? sum : nil
    }

    func money(_ amount: Double) -> String {
        let symbol = currency == "CNY" ? "¥" : "$"
        if amount > 0 && amount < 0.0001 { return "<" + symbol + "0.0001" }
        return symbol + amount.formatted(.number.precision(.fractionLength(amount > 0 && amount < 0.01 ? 4 : 2)))
    }
}

struct UsagePricingSheet: View {
    let owner: ButlerViewModel
    @State private var draft: UsagePricing
    @State private var failed = false
    @State private var expanded: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dismiss) private var dismiss

    init(owner: ButlerViewModel, expandedModel: String? = nil) {
        _expanded = State(initialValue: expandedModel)
        self.owner = owner
        _draft = State(initialValue: owner.preferences.pricing)
    }

    private var keys: [String] {
        Set(draft.models.keys).union(owner.claudeUsage?.models.keys.map { $0 } ?? []).sorted()
    }

    var body: some View {
        let keys = self.keys
        let names = Dictionary(grouping: keys, by: ModelCatalog.formatDisplayName)
        let style = owner.preferences.panelAppearance
        let colors = DetailPalette(style, systemScheme)
        let scheme: ColorScheme = style == .classic ? .dark : colors.scheme
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(L("价格管理", "Pricing")).font(.title3.weight(.semibold))
                Spacer()
                Text(L("倍率", "Multiplier")).foregroundStyle(.secondary)
                TextField("1", text: Binding(get: { draft.multiplier ?? "" }, set: { draft.multiplier = $0.isEmpty ? nil : $0 }))
                    .frame(width: 52).monospacedDigit()
                    .help(L("适用于全部线路的估算，日志金额不变", "Applies to estimates across all routes, excluding logged costs"))
                Picker(L("币种", "Currency"), selection: $draft.currency) {
                    Text("USD").tag("USD")
                    Text("CNY").tag("CNY")
                }.labelsHidden().pickerStyle(.segmented).frame(width: 112)
            }
            HStack(spacing: 16) {
                ForEach([1, 7, 30], id: \.self) { span in
                    let days = Array((owner.claudeUsage?.days ?? []).suffix(span))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(span == 1 ? L("今天", "Today") : L("近 \(span) 天", "\(span) days"))
                            .font(.callout).foregroundStyle(.secondary)
                        Text(draft.estimate(days).map(draft.money) ?? "—")
                            .font(FontPalette.serif(size: 25, display: true, medium: true))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.help(L("全部线路 · 预估费用", "Estimated cost across all routes"))
            if draft.currency == "CNY" {
                Text(L("人民币按手填单价计算，不自动换汇。", "CNY uses manual rates without conversion."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                Divider()
                if keys.isEmpty {
                    Text(L("近 30 天暂无模型记录", "No models in the last 30 days"))
                        .foregroundStyle(.secondary).padding(.vertical, 16)
                } else {
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(keys, id: \.self) { key in
                                    let name = ModelCatalog.formatDisplayName(key)
                                    modelRow(key, label: names[name]?.count == 1 ? name : key).id(key)
                                    Divider()
                                }
                            }
                        }
                        .frame(height: min(310, CGFloat(keys.count * 45 + (expanded == nil ? 0 : 104))))
                        .onChange(of: expanded) { _, key in
                            if let key { reader.scrollTo(key, anchor: .center) }
                        }
                    }
                }
            }
            HStack {
                let valid = draft.factor != nil && draft.models.values.allSatisfy(\.valid)
                if !valid { Text(L("请填非负数字，小数用英文句点", "Use nonnegative numbers and a decimal point")).foregroundStyle(.red) }
                if failed { Text(L("保存失败", "Save failed")).foregroundStyle(.red) }
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存", "Save")) {
                    do { try owner.savePricing(draft); dismiss() } catch { failed = true }
                }.keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }
        .padding(22).frame(width: 536).fixedSize(horizontal: false, vertical: true)
        .onChange(of: keys) { _, names in
            if let expanded, !names.contains(expanded) { self.expanded = nil }
        }
        .textFieldStyle(.roundedBorder)
        .foregroundStyle(colors.ink)
        .tint(colors.accent)
        .background(colors.canvas)
        .presentationBackground(colors.canvas)
        .environment(\.colorScheme, scheme)
        .preferredColorScheme(scheme)
    }

    private func modelRow(_ key: String, label: String) -> some View {
        let totals = owner.claudeUsage?.models[key] ?? .init()
        let base = draft.defaults(key)
        let manual = draft.models[key] ?? .init()
        let rates = Binding(get: { draft.models[key] ?? .init() }, set: { draft.models[key] = $0 == .init() ? nil : $0 })
        let open = expanded == key
        let amount = draft.cost(key, totals)
        let source: String = {
            if !manual.valid { return L("检查单价", "Invalid rate") }
            if totals.calls > 0 && amount == nil { return L("缺少单价", "Missing rate") }
            if manual != .init() { return L("手动", "Manual") }
            if totals.recorded.calls > 0 && draft.currency == "USD" {
                return totals.recorded.calls == totals.calls ? L("日志", "Log") : L("部分日志", "Mixed")
            }
            return base == .init() ? "" : L("参考价", "List price")
        }()
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    expanded = open ? nil : key
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right").font(.caption.weight(.medium))
                        .rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(.secondary)
                    Text(label).font(.body.weight(.medium))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(source).font(.caption).foregroundStyle(.secondary)
                    Text(totals.calls > 0 ? amount.map(draft.money) ?? "—" : "—")
                        .monospacedDigit().frame(minWidth: 64, alignment: .trailing)
                }.frame(height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).help(key).accessibilityHint(L("编辑单价", "Edit rates"))
            if open {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L("每百万 Token", "Per million tokens")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if manual != .init() {
                            Button(L("重置", "Reset")) { draft.models[key] = nil }.controlSize(.small)
                        } else if base != .init() {
                            Text("LiteLLM").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        field(L("输入", "Input"), rates.input, totals.input, base.input)
                        field(L("输出", "Output"), rates.output, totals.output, base.output)
                        field(L("缓存读取", "Cache read"), rates.read, totals.cacheRead, base.read)
                        field(L("缓存写入", "Cache write"), rates.write, totals.cacheWrite - totals.hourWrite, base.write)
                        if totals.hourWrite > 0 || manual.hour != nil {
                            field(L("写入 1 小时", "Write 1h"), Binding(get: { manual.hour ?? "" }, set: { rates.wrappedValue.hour = $0.isEmpty ? nil : $0 }),
                                  totals.hourWrite, manual.write.isEmpty ? base.hour ?? "" : manual.write)
                        }
                    }
                }.padding(.bottom, 12).frame(minHeight: 104, alignment: .top)
                .help(L("灰字为参考单价。手填后按该模型用量重算，下方为近 30 天用量。", "Gray prices are defaults. Manual rates override logged costs. Counts cover 30 days."))
            }
        }
    }

    private func field(_ name: String, _ rate: Binding<String>, _ count: Int, _ suggested: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.caption)
            TextField(suggested.isEmpty ? "—" : suggested, text: rate).accessibilityLabel(name)
            Text(count.formatted()).monospacedDigit().font(.caption).foregroundStyle(.secondary)
        }
    }
}
