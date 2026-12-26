import AppKit
@testable import ButlerCore
import Testing
@testable import ClaudeCodeButlerApp

@MainActor func configureVisualLanguage() {
    if ProcessInfo.processInfo.environment["BUTLER_VISUAL_LANGUAGE"] == "en" {
        AppLanguage.shared.select(.english, defaults: UserDefaults(suiteName: "ButlerVisualTests")!)
    }
}

struct LanguageTests {
    @Test func resolve() {
        #expect(LanguageChoice.system.usesEnglish(["en-GB"]))
        #expect(!LanguageChoice.system.usesEnglish(["zh-Hans-US"]))
        #expect(LanguageChoice.english.usesEnglish(["zh-CN"]))
        #expect(!LanguageChoice.chinese.usesEnglish(["en-US"]))
    }

    @MainActor @Test func persistence() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let language = AppLanguage()
        language.load(from: defaults)
        #expect(language.choice == .system)
        language.select(.english, defaults: defaults)
        let reopened = AppLanguage()
        reopened.load(from: defaults)
        #expect(reopened.choice == .english)
    }
}

@MainActor
struct EnglishInterfaceTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_VISUAL_LANGUAGE"] == "en"))
    func englishLabels() throws {
        configureVisualLanguage()
        _ = NSApplication.shared
        let menu = AppDelegate().dockMenu(preferences: AppPreferences())
        #expect(menu.item(withTitle: "Settings…")?.keyEquivalent == ",")
        #expect(QuotaDisplay.remaining.title == "Remaining")
        #expect(QuotaDisplay.used.title == "Used")
        #expect(localizedTitle(WorkspacePage.account.rawValue) == "Account & Plan")
        #expect(routeMessage("连接失败(服务异常(500))") == "Connection failed (Service error (500))")
        #expect(routeMessage("我的线路") == "我的线路")
    }
}
