import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI

struct SafeguardsReportView: View {
    let payload: SafeguardsPayload
    let close: () -> Void

    @State private var expandedRowID: String?
    @State private var featuredIndex: Int = 0

    @Environment(\.panelAppearance) private var detailStyle
    @Environment(\.colorScheme) private var detailScheme
    private var colors: DetailPalette { DetailPalette(detailStyle, detailScheme) }
    private var ink: Color { !detailStyle.usesMacControls ? Color(red: 0.078, green: 0.078, blue: 0.075) : colors.ink }
    private var canvas: Color { !detailStyle.usesMacControls ? Color(red: 0.961, green: 0.953, blue: 0.933) : colors.canvas }
    private var card: Color { !detailStyle.usesMacControls ? Color(red: 0.988, green: 0.984, blue: 0.973) : colors.card }
    private var expandedSand: Color { !detailStyle.usesMacControls ? Color(red: 0.910, green: 0.894, blue: 0.855) : ink.opacity(0.08) }
    private var sandPill: Color { !detailStyle.usesMacControls ? Color(red: 0.906, green: 0.890, blue: 0.851) : ink.opacity(0.10) }
    private var divider: Color { !detailStyle.usesMacControls ? Color(red: 0.847, green: 0.824, blue: 0.780) : ink.opacity(0.16) }
    private var terracotta: Color { !detailStyle.usesMacControls ? Color(red: 0.851, green: 0.467, blue: 0.341) : colors.accent }
    private var blue: Color { !detailStyle.usesMacControls ? Color(red: 0.141, green: 0.388, blue: 0.851) : colors.accent }

    private struct TableEntry: Identifiable {
        let id: String
        let title: String
        let host: String
        let summary: String
        let detail: String
        let category: String
        let tagLabel: String
        let isRestricted: Bool
        let topUpURL: String?
        let modelErrors: [(model: String, reason: String)]
        let supportedCount: Int
        let supports1M: Bool
    }

    private var healthyRoutes: [RouteEntry] { payload.routes.filter { payload.activeBans[$0.id] == nil } }
    private var restrictedRoutes: [RouteEntry] { payload.routes.filter { payload.activeBans[$0.id] != nil } }

    private var tableEntries: [TableEntry] {
        var list: [TableEntry] = []
        for route in restrictedRoutes {
            let ban = payload.activeBans[route.id]
            let errs = route.modelErrors.sorted { $0.key < $1.key }.map { (ModelCatalog.formatDisplayName($0.key), $0.value) }
            list.append(TableEntry(
                id: "ban:\(route.id)", title: route.name, host: route.host,
                summary: ban?.detail ?? L("当前条件受限", "Restricted"),
                detail: L("\(ban?.detail ?? "当前条件受限")。该站点共返回 \(route.supportedModels.count) 个可用模型\(route.supports1M ? "，支持 1M 上下文" : "，暂不支持 1M 上下文")。", "\(ban?.detail ?? "Restricted"). Models: \(route.supportedModels.count)\(route.supports1M ? " · 1M supported" : " · No 1M")"),
                category: "Safeguards", tagLabel: ban?.badge ?? L("受限", "Limited"), isRestricted: true,
                topUpURL: route.topUpURL, modelErrors: errs,
                supportedCount: route.supportedModels.count, supports1M: route.supports1M
            ))
        }
        for route in healthyRoutes {
            let errs = route.modelErrors.sorted { $0.key < $1.key }.map { (ModelCatalog.formatDisplayName($0.key), $0.value) }
            list.append(TableEntry(
                id: "ok:\(route.id)", title: route.name, host: route.host,
                summary: L("支持 \(route.supportedModels.count) 个模型\(route.supports1M ? " · 含 1M 上下文" : " · 无 1M")", "Models: \(route.supportedModels.count)\(route.supports1M ? " · 1M supported" : " · No 1M")"),
                detail: L("已通过被动只读探针（GET /v1/models）校验，当前模型及路由可正常启动会话。", "Read-only GET /v1/models passed. Ready to start a session."),
                category: "Active", tagLabel: L("可用", "Available"), isRestricted: false,
                topUpURL: route.topUpURL, modelErrors: errs,
                supportedCount: route.supportedModels.count, supports1M: route.supports1M
            ))
        }
        for item in payload.removed {
            list.append(TableEntry(
                id: "rm:\(item.id)", title: item.name, host: item.host,
                summary: routeMessage(item.reason) + (item.check?.milliseconds.map { " · \($0) ms" } ?? ""),
                detail: L("探针检测失败：\(item.reason)。已自动从可用列表隔离，防止终端启动报错。", "Check failed: \(routeMessage(item.reason)). Removed to prevent launch errors.") + (item.check.map { "\n" + $0.datedStatus } ?? ""),
                category: "Disrupted", tagLabel: L("已剔除", "Removed"), isRestricted: true,
                topUpURL: "https://\(item.host)", modelErrors: [],
                supportedCount: 0, supports1M: false
            ))
        }
        return list
    }

    private var workflowSteps: [(title: String, detail: String)] {
        let total = payload.routes.count + payload.removed.count
        return [
            ("Detect", L("通过只读 GET /v1/models 轮询全部 \(total) 条路线状态与模型接口。", "Check \(total) routes with read-only GET /v1/models requests.")),
            ("Investigate", L("逐站核验实际支持的模型清单与 1M 上下文窗口声明。", "Verify each provider’s models and 1M context support.")),
            ("Attribute", L("定位欠费、连接超时、无可用渠道或模型受限的具体站点。", "Identify billing, timeout, channel and model issues.")),
            ("Disrupt", L("自动剔除 \(payload.removed.count) 条失效站，拦截 \(restrictedRoutes.count) 条受限路线。", "Removed \(payload.removed.count) invalid routes and blocked \(restrictedRoutes.count) restricted routes.")),
            ("Strengthen", L("主面板将受限路线翻转为「已暂停」封印，防止终端误调用。", "Pause restricted routes to prevent accidental use.")),
            ("Share", L("在此汇总详细封禁原因与 \(healthyRoutes.count) 条健康可用路线。", "Review block reasons and \(healthyRoutes.count) healthy routes."))
        ]
    }

    private var featuredEntries: [TableEntry] {
        let issues = tableEntries.filter(\.isRestricted)
        return issues.isEmpty ? tableEntries : issues
    }

    var body: some View {
        let entries = tableEntries
        let featured = featuredEntries
        let safeFeaturedIdx = featured.isEmpty ? 0 : (featuredIndex % featured.count + featured.count) % featured.count
        let activeFeatured = featured.isEmpty ? nil : featured[safeFeaturedIdx]
        let activeExpandedID = expandedRowID ?? entries.first?.id

        VStack(alignment: .leading, spacing: 36) {
            HStack(spacing: 6) {
                Button(action: close) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left").font(.system(size: 10, weight: .semibold))
                        Text(L("返回", "Back")).font(FontPalette.sans(size: 11, medium: true))
                    }
                    .foregroundStyle(ink)
                    .padding(.horizontal, 10).padding(.vertical, 4.5)
                    .background(sandPill, in: Capsule())
                }
                .buttonStyle(.plain)

                navPill("Routes")
                navPill("Safeguards", hasChevron: true)
                navPill("Models", hasChevron: true)
                Spacer()
                Image(systemName: "asterisk").font(.system(size: 16, weight: .bold)).foregroundStyle(terracotta)
                Spacer()
                navPill(payload.enable1M ? "\(payload.selectedModelLabel) · 1M" : payload.selectedModelLabel, hasChevron: true)
                navPill(L("可用 \(healthyRoutes.count)/\(payload.routes.count + payload.removed.count)", "Ready \(healthyRoutes.count)/\(payload.routes.count + payload.removed.count)"))
            }

            HStack(alignment: .top, spacing: 28) {
                Text("Route Intelligence")
                    .font(FontPalette.sans(size: 32, bold: true))
                    .tracking(-0.7)
                    .foregroundStyle(ink)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(L("路线风控持续探测各 Claude 中转站的实际模型清单与 1M 上下文限制，并与 Safeguards 规则联动拦截欠费、超时或受限渠道，实时公开每一条路线的封禁与剔除明细。", "Safeguards checks models and 1M support, then pauses routes with billing issues, timeouts or restrictions. Review the reasons below."))
                    .font(FontPalette.serif(size: 14, display: false, medium: false))
                    .foregroundStyle(ink.opacity(0.88))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 12) {
                Text("HOW WE WORK")
                    .font(FontPalette.mono(size: 10, medium: true))
                    .foregroundStyle(ink.opacity(0.62))
                    .tracking(0.8)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 6), spacing: 12) {
                    ForEach(workflowSteps, id: \.title) { step in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(step.title).font(FontPalette.sans(size: 12.5, medium: true)).foregroundStyle(ink)
                            Text(step.detail).font(FontPalette.sans(size: 10.5)).foregroundStyle(ink.opacity(0.68))
                                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.bottom, 6)

            if let item = activeFeatured {
                VStack(alignment: .leading, spacing: 18) {
                    Rectangle().fill(divider).frame(height: 0.7)
                    HStack(alignment: .top, spacing: 26) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Button {
                                    withAnimation(.spring(duration: 0.25, bounce: 0.12)) { expandedRowID = item.id }
                                } label: {
                                    Text("···").font(.system(size: 10.5, weight: .bold)).foregroundStyle(ink.opacity(0.74))
                                        .padding(.horizontal, 8).padding(.vertical, 3).background(sandPill, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                Text(item.category).font(FontPalette.sans(size: 11, medium: true)).foregroundStyle(ink.opacity(0.68))
                                Text(item.host).font(FontPalette.mono(size: 10.5)).foregroundStyle(ink.opacity(0.50)).lineLimit(1)
                            }
                            Text("\(item.title)：\(item.tagLabel)")
                                .font(FontPalette.sans(size: 22, medium: true)).foregroundStyle(ink).lineSpacing(2)
                            Text(item.detail)
                                .font(FontPalette.sans(size: 12.5)).foregroundStyle(ink.opacity(0.68))
                                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 10)
                            HStack(spacing: 12) {
                                Button { withAnimation(.snappy(duration: 0.22)) { featuredIndex -= 1 } } label: {
                                    Image(systemName: "arrow.left").font(.system(size: 11, weight: .medium)).foregroundStyle(ink.opacity(0.75))
                                        .frame(width: 28, height: 28)
                                        .background(card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(divider, lineWidth: 0.6))
                                }
                                .buttonStyle(.plain)
                                Text(String(format: "%02d / %02d", safeFeaturedIdx + 1, featured.count))
                                    .font(FontPalette.mono(size: 11, medium: true)).foregroundStyle(ink.opacity(0.72))
                                Button { withAnimation(.snappy(duration: 0.22)) { featuredIndex += 1 } } label: {
                                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium)).foregroundStyle(ink.opacity(0.75))
                                        .frame(width: 28, height: 28)
                                        .background(card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(divider, lineWidth: 0.6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(width: 268, alignment: .leading)
                        .frame(maxHeight: .infinity, alignment: .topLeading)

                        editorialCollageArtwork.frame(maxWidth: .infinity)
                    }
                    .frame(height: 235)
                }
            }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("TITLE").frame(width: 155, alignment: .leading)
                    Text("DESCRIPTION").frame(maxWidth: .infinity, alignment: .leading)
                    Text("CATEGORY").frame(width: 82, alignment: .leading)
                    Text("STATUS").frame(width: 72, alignment: .leading)
                    Image(systemName: "point.3.connected.trianglepath.dotted").font(.system(size: 11)).frame(width: 34, alignment: .trailing)
                }
                .font(FontPalette.mono(size: 9.5, medium: true))
                .foregroundStyle(ink.opacity(0.55))
                .padding(.vertical, 8).padding(.horizontal, 10)

                ForEach(entries) { entry in
                    if activeExpandedID == entry.id {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.title).font(FontPalette.sans(size: 13.5, medium: true)).foregroundStyle(ink)
                                        Text(entry.host).font(FontPalette.mono(size: 10)).foregroundStyle(ink.opacity(0.52))
                                    }
                                    Spacer(minLength: 8)
                                    nodeChainGraphic
                                }
                                .frame(width: 155, alignment: .leading)

                                Text(entry.detail).font(FontPalette.sans(size: 12)).foregroundStyle(ink.opacity(0.84))
                                    .lineSpacing(2.5).frame(maxWidth: .infinity, alignment: .leading)
                                Text(entry.category).font(FontPalette.sans(size: 12)).foregroundStyle(ink.opacity(0.75))
                                    .frame(width: 82, alignment: .leading)
                                Text(entry.tagLabel).font(FontPalette.sans(size: 12))
                                    .foregroundStyle(entry.isRestricted ? terracotta : ink.opacity(0.78))
                                    .frame(width: 72, alignment: .leading)
                                Button {
                                    withAnimation(.spring(duration: 0.25, bounce: 0.12)) { expandedRowID = "" }
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(colors.inverse)
                                        .frame(width: 28, height: 18).background(ink, in: Capsule())
                                }
                                .buttonStyle(.plain).frame(width: 34, alignment: .trailing)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                Text("Related details").font(FontPalette.sans(size: 11.5, medium: true)).foregroundStyle(ink)
                                HStack(spacing: 8) {
                                    if entry.modelErrors.isEmpty {
                                        subCard(
                                            tag: entry.category,
                                            subtitle: entry.supports1M ? "1M Context" : "Standard",
                                            title: entry.supportedCount > 0 ? L("已开放 \(entry.supportedCount) 个可用模型", "Available models: \(entry.supportedCount)") : entry.summary
                                        )
                                    } else {
                                        ForEach(entry.modelErrors.prefix(3), id: \.model) { err in
                                            subCard(tag: L("受限模型", "Restricted models"), subtitle: err.model, title: routeMessage(err.reason))
                                        }
                                    }
                                    if let urlStr = entry.topUpURL, let url = URL(string: urlStr) {
                                        Button { NSWorkspace.shared.open(url) } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 6) {
                                                    Text("Console").font(FontPalette.sans(size: 10, medium: true)).foregroundStyle(ink.opacity(0.56))
                                                    Text(entry.host).font(FontPalette.mono(size: 9.5)).foregroundStyle(ink.opacity(0.45)).lineLimit(1)
                                                }
                                                Text(L("前往站点控制台 ↗", "Provider console ↗")).font(FontPalette.sans(size: 11.5, medium: true)).foregroundStyle(blue)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                            .background(card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(divider, lineWidth: 0.55))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(14).background(expandedSand, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).padding(.vertical, 4)
                    } else {
                        HStack(alignment: .center, spacing: 12) {
                            Text(entry.title).font(FontPalette.sans(size: 12, medium: true)).foregroundStyle(ink).lineLimit(1).frame(width: 155, alignment: .leading)
                            Text(entry.summary).font(FontPalette.sans(size: 11.5)).foregroundStyle(ink.opacity(0.68)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(entry.category).font(FontPalette.sans(size: 11.5)).foregroundStyle(ink.opacity(0.75)).frame(width: 82, alignment: .leading)
                            Text(entry.tagLabel).font(FontPalette.sans(size: 11.5)).foregroundStyle(entry.isRestricted ? terracotta : ink.opacity(0.70)).frame(width: 72, alignment: .leading)
                            Button {
                                withAnimation(.spring(duration: 0.26, bounce: 0.12)) { expandedRowID = entry.id }
                            } label: {
                                Text("···").font(.system(size: 11, weight: .bold)).foregroundStyle(ink.opacity(0.72))
                                    .frame(width: 28, height: 18).background(sandPill, in: Capsule())
                            }
                            .buttonStyle(.plain).frame(width: 34, alignment: .trailing)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 9)
                        Rectangle().fill(divider).frame(height: 0.55)
                    }
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(canvas, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.black.opacity(0.10), lineWidth: 0.65).allowsHitTesting(false))
        .environment(\.colorScheme, colors.scheme)
    }

    private func navPill(_ label: String, hasChevron: Bool = false) -> some View {
        HStack(spacing: 3) {
            Text(label).font(FontPalette.sans(size: 11, medium: true))
            if hasChevron { Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).opacity(0.6) }
        }
        .foregroundStyle(ink.opacity(0.84))
        .padding(.horizontal, 10).padding(.vertical, 4.5)
        .background(sandPill, in: Capsule())
    }

    private var nodeChainGraphic: some View {
        Canvas { ctx, size in
            let points = [
                CGPoint(x: 10, y: size.height * 0.72),
                CGPoint(x: size.width * 0.28, y: size.height * 0.62),
                CGPoint(x: size.width * 0.54, y: size.height * 0.44),
                CGPoint(x: size.width * 0.76, y: size.height * 0.30),
                CGPoint(x: size.width - 10, y: size.height * 0.24)
            ]
            var line = Path()
            line.move(to: points[0])
            for p in points.dropFirst() { line.addLine(to: p) }
            ctx.stroke(line, with: .color(ink.opacity(0.32)), lineWidth: 0.9)
            let nodeColors: [Color] = [ink.opacity(0.55), Color(red: 0.56, green: 0.62, blue: 0.70), terracotta, Color(red: 0.44, green: 0.54, blue: 0.38), ink.opacity(0.45)]
            for (idx, p) in points.enumerated() {
                let r: CGFloat = idx == 1 ? 7 : (idx == 2 ? 6 : 5)
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(nodeColors[idx]))
                ctx.stroke(Path(ellipseIn: rect), with: .color(ink.opacity(0.25)), lineWidth: 0.6)
            }
        }
        .frame(width: 156, height: 34)
    }

    private var editorialCollageArtwork: some View {
        HStack(spacing: 0) {
            ZStack {
                Color(red: 0.961, green: 0.859, blue: 0.471)
                Canvas { ctx, size in
                    var swatch = Path()
                    swatch.move(to: CGPoint(x: size.width * 0.14, y: size.height * 0.56))
                    swatch.addLine(to: CGPoint(x: size.width * 0.42, y: size.height * 0.35))
                    swatch.addLine(to: CGPoint(x: size.width * 0.78, y: size.height * 0.47))
                    swatch.addLine(to: CGPoint(x: size.width * 0.66, y: size.height * 0.58))
                    swatch.closeSubpath()
                    ctx.fill(swatch, with: .color(Color(red: 0.976, green: 0.969, blue: 0.945)))
                    var grid = Path()
                    var gx = size.width * 0.14
                    while gx < size.width * 0.78 { grid.move(to: CGPoint(x: gx, y: size.height * 0.34)); grid.addLine(to: CGPoint(x: gx, y: size.height * 0.60)); gx += 12 }
                    var gy = size.height * 0.34
                    while gy < size.height * 0.60 { grid.move(to: CGPoint(x: size.width * 0.14, y: gy)); grid.addLine(to: CGPoint(x: size.width * 0.78, y: gy)); gy += 12 }
                    ctx.drawLayer { layerCtx in layerCtx.clip(to: swatch); layerCtx.stroke(grid, with: .color(ink.opacity(0.16)), lineWidth: 0.6) }
                    let center = CGPoint(x: size.width * 0.50, y: size.height * 0.54)
                    let radius = min(size.width, size.height) * 0.27
                    let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                    ctx.stroke(ring, with: .color(Color(red: 0.26, green: 0.27, blue: 0.29)), lineWidth: 4.5)
                    ctx.stroke(ring, with: .color(Color.white.opacity(0.55)), lineWidth: 1.2)
                    var stem = Path(); stem.move(to: CGPoint(x: center.x, y: center.y + radius)); stem.addLine(to: CGPoint(x: center.x, y: size.height))
                    ctx.stroke(stem, with: .color(Color(red: 0.32, green: 0.33, blue: 0.35)), lineWidth: 7)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ZStack {
                Color(red: 0.847, green: 0.824, blue: 0.753)
                Canvas { ctx, size in
                    let step: CGFloat = 22
                    var grid = Path()
                    var x: CGFloat = 0
                    while x <= size.width { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                    var y: CGFloat = 0
                    while y <= size.height { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                    ctx.stroke(grid, with: .color(ink.opacity(0.52)), lineWidth: 0.75)
                    let red = Color(red: 0.949, green: 0.188, blue: 0.149)
                    for (col, row) in [(6, 3), (3, 6), (5, 8)] {
                        let rect = CGRect(x: CGFloat(col) * step + 0.7, y: CGFloat(row) * step + 0.7, width: step - 1.4, height: step - 1.4)
                        ctx.fill(Path(rect), with: .color(red))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 235)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func subCard(tag: String, subtitle: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(tag).font(FontPalette.sans(size: 10, medium: true)).foregroundStyle(ink.opacity(0.56))
                Text(subtitle).font(FontPalette.mono(size: 9.5)).foregroundStyle(ink.opacity(0.45)).lineLimit(1)
            }
            Text(title).font(FontPalette.sans(size: 11.5, medium: true)).foregroundStyle(ink).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(divider, lineWidth: 0.55))
    }
}
