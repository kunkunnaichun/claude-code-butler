import ButlerDesignSystem
import AppKit
import SwiftUI
import ButlerCore
import Testing
@testable import ClaudeCodeButlerApp

struct UsagePricingTests {
    @Test func ratesAndCoverage() {
        let totals = ClaudeUsageSnapshot.Totals(calls: 1, input: 1_000_000, output: 500_000, cacheRead: 200_000, cacheWrite: 100_000)
        let day = ClaudeUsageSnapshot.Day(date: .now, totals: totals, models: ["a": totals])
        let other = ClaudeUsageSnapshot.Day(date: .distantPast, totals: totals, models: ["b": totals])
        var pricing = UsagePricing()
        #expect(pricing.estimate([day]) == nil)
        pricing.models["a"] = .init(input: "2", output: "4", read: "0.5", write: "3")
        #expect(pricing.estimate([day]) == 4.4)
        #expect(pricing.estimate([day, day]) == 8.8)
        #expect(pricing.estimate([day, other]) == nil)
        pricing.models["b"] = .init(input: "0", output: "0", read: "0", write: "0")
        #expect(pricing.estimate([other]) == 0)
        #expect(pricing.estimate([day, other]) == 4.4)
        pricing.models["a"]?.read = ""
        #expect(pricing.estimate([day]) == nil)
        #expect(pricing.estimate([]) == nil)
        for text in ["-1", "nan", "1,000", "Inf", "1..2"] {
            #expect(!UsagePricing.Rates(input: text).valid)
        }
    }

    @MainActor @Test func persisted() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = StoragePaths(homeDirectory: home)
        let model = ButlerViewModel(storagePaths: paths)
        let pricing = UsagePricing(currency: "CNY", models: ["demo": .init(input: "0.5")])
        try model.savePricing(pricing)
        #expect(ButlerViewModel(storagePaths: paths).preferences.pricing == pricing)
    }

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_STUDIO_CAPTURE"] != nil))
    func pricingCapture() async throws {
        configureVisualLanguage()
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_STUDIO_CAPTURE"])
        _ = NSApplication.shared
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = try StudioPreview.makeModel(home: home)
        for key in model.claudeUsage?.models.keys.map({ $0 }) ?? [] {
            model.preferences.pricing.models[key] = .init(input: "2", output: "10", read: "0.2", write: "2.5")
        }
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        defer { window.close() }
        let host = NSHostingView(rootView: UsagePricingSheet(owner: model).fixedSize())
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.center()
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(400))
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir + "/pricing-example.png"]
        try shot.run()
        shot.waitUntilExit()
        #expect(shot.terminationStatus == 0)
    }
}

extension UsagePricingTests {
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_PRICING_OUTPUT"] != nil))
    func pricingSheetThemes() async throws {
        configureVisualLanguage()
        _ = NSApplication.shared
        let dir = try #require(ProcessInfo.processInfo.environment["BUTLER_PRICING_OUTPUT"])
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let model = try StudioPreview.makeModel(home: home)
        for style in PanelAppearance.allCases {
            model.preferences.panelAppearance = style
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let expanded = ProcessInfo.processInfo.environment["BUTLER_PRICING_EXPANDED"] != nil
            let root = Color.clear.sheet(isPresented: .constant(true)) {
                UsagePricingSheet(owner: model, expandedModel: expanded ? model.claudeUsage?.models.keys.sorted().first : nil)
            }.panelTheme(style, system: .light)
            window.contentView = NSHostingView(rootView: root)
            window.center()
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(480))
            let sheet = try #require(window.attachedSheet)
            defer { window.endSheet(sheet) }
            let view = try #require(sheet.contentView)
            #expect((expanded ? 360...440 : 260...330).contains(view.bounds.height))
            #expect(view.bounds.width >= 530)
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/pricing-" + style.rawValue + ".png"))
        }
    }
}

extension UsagePricingTests {
    @Test func bundledPricesAndAliases() throws {
        let catalog = try #require(ModelCatalog.loadBundled())
        for model in catalog.allModels {
            #expect(UsagePricing.lookup(model.id) != nil)
        }
        for name in ["anthropic/claude-sonnet-4-6", "Sonnet-4.6", "claude-sonnet-4-6-20261001[1m]",
                     "us.anthropic.claude-sonnet-4-6-2026-10-01-v1:0", "CLAUDE-SONNET-4-6-latest"] {
            #expect(UsagePricing.lookup(name)?.input == "3")
        }
        #expect(UsagePricing.lookup("moonshot/kimi-k2.5")?.input == "0.6")
        #expect(UsagePricing.lookup("claude-sonnet-4-6-special") == nil)
        #expect(UsagePricing.lookup("claude-opus-99") == nil)
        let old = try JSONDecoder().decode(UsagePricing.self, from: Data(#"{"currency":"USD","models":{"x":{"input":"1","output":"2","read":"0","write":"0"}}}"#.utf8))
        #expect(old.factor == 1 && old.models["x"]?.input == "1")
    }

    @Test func logAndFallback() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: .now)
        let key = "claude-sonnet-4-6"
        let entries = [
            ("a", "0.25", #""input_tokens":1000000"#),
            ("a", "0.25", #""input_tokens":1000000"#),
            ("b", "0", #""output_tokens":1000000"#),
            ("c", "null", #""input_tokens":1000000"#),
            ("d", #""bad""#, #""cache_creation":{"ephemeral_1h_input_tokens":1000000,"ephemeral_5m_input_tokens":1000000}"#)
        ]
        let lines = entries.map { id, cost, usage in
            #"{"type":"assistant","timestamp":"\#(stamp)","costUSD":\#(cost),"message":{"id":"\#(id)","model":"\#(key)","usage":{\#(usage)}}}"#
        }
        try lines.joined(separator: "\n").write(to: home.appendingPathComponent("demo.jsonl"), atomically: true, encoding: .utf8)
        let usage = try #require(ClaudeUsageReader().read(folder: home))
        #expect(usage.month.calls == 4)
        #expect(usage.month.hourWrite == 1_000_000)
        #expect(usage.month.recorded.calls == 2)
        var pricing = UsagePricing()
        #expect(pricing.estimate(usage.days) == 13)
        pricing.multiplier = "0.5"
        #expect(pricing.estimate(usage.days) == 6.625)
        pricing.models[key] = .init(input: "1", output: "2", read: "0", write: "3")
        #expect(pricing.estimate(usage.days) == 5)
        pricing.models = [:]
        pricing.currency = "CNY"
        #expect(pricing.estimate(usage.days) == nil)
    }
}
