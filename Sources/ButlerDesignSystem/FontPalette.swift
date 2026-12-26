import ButlerCore
import CoreText
import Foundation
import SwiftUI

/// Detects locally installed Anthropic fonts (Variable, Web, or Static PostScript names) at runtime
/// and registers readable `.ttf`/`.otf` files from an already-installed Claude Desktop app strictly
/// in-process (`CTFontManagerRegisterFontsForURL(..., .process, nil)`) without copying, extracting,
/// or bundling any proprietary font files. Falls back to macOS system fonts + PingFang SC.
public enum FontPalette {
    public struct ProfileStatus: Sendable, Equatable {
        public let usesLocalAnthropicFonts: Bool
        public let registeredFromClaudeApp: Bool

        public var summary: String {
            if usesLocalAnthropicFonts {
                return registeredFromClaudeApp
                    ? L("Claude 桌面端字体 + 苹方", "Claude Desktop + PingFang")
                    : L("本地 Anthropic 字体 + 苹方", "Local Anthropic + PingFang")
            }
            return L("macOS 系统推荐字体 + 苹方", "macOS system + PingFang")
        }
    }

    private static let serifDisplayMediumCandidates = [
        "AnthropicSerifVariable-DisplayMedium",
        "AnthropicSerifText-Regular",
        "AnthropicSerifWebWeb-TextLight"
    ]
    private static let serifDisplayRegularCandidates = [
        "AnthropicSerifVariable-DisplayRegular",
        "AnthropicSerifText-Regular",
        "AnthropicSerifWebWeb-TextLight"
    ]
    private static let serifTextMediumCandidates = [
        "AnthropicSerifVariable-TextMedium",
        "AnthropicSerifText-Regular",
        "AnthropicSerifWebWeb-TextLight"
    ]
    private static let serifTextRegularCandidates = [
        "AnthropicSerifVariable-TextRegular",
        "AnthropicSerifWebWeb-TextLight",
        "AnthropicSerifText-Regular"
    ]
    private static let sansBoldCandidates = [
        "AnthropicSansVariable-TextBold",
        "AnthropicSansWebWeb-TextRegular"
    ]
    private static let sansMediumCandidates = [
        "AnthropicSansVariable-TextMedium",
        "AnthropicSansWebWeb-TextRegular"
    ]
    private static let sansRegularCandidates = [
        "AnthropicSansVariable-TextRegular",
        "AnthropicSansWebWeb-TextRegular"
    ]
    private static let monoMediumCandidates = [
        "AnthropicMonoWebWeb-Medium",
        "AnthropicMonoWebWeb-Regular"
    ]
    private static let monoRegularCandidates = [
        "AnthropicMonoWebWeb-Regular"
    ]

    private static let initialized: ProfileStatus = {
        let fm = FileManager.default
        func registerFonts(in directory: URL) -> Bool {
            guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
                return false
            }
            var registeredAny = false
            for url in files where ["otf", "ttf", "ttc"].contains(url.pathExtension.lowercased()) {
                if CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) {
                    registeredAny = true
                }
            }
            return registeredAny
        }

        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true) {
            _ = registerFonts(in: resURL)
        }
        let userFontsDir = StoragePaths().applicationSupportDirectory.appendingPathComponent("Fonts", isDirectory: true)
        _ = registerFonts(in: userFontsDir)

        // Read-only in-process registration of standalone fonts inside a locally installed Claude Desktop app.
        let claudeFontDirs = [
            URL(fileURLWithPath: "/Applications/Claude.app/Contents/Resources/fonts", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Claude.app/Contents/Resources/fonts", isDirectory: true)
        ]
        var fromClaudeApp = false
        for dir in claudeFontDirs {
            if registerFonts(in: dir) {
                fromClaudeApp = true
            }
        }

        let hasLocalAnthropic = firstAvailable(sansRegularCandidates) != nil
            || firstAvailable(serifTextRegularCandidates) != nil
            || firstAvailable(monoRegularCandidates) != nil
        return ProfileStatus(
            usesLocalAnthropicFonts: hasLocalAnthropic,
            registeredFromClaudeApp: fromClaudeApp
        )
    }()

    public static var status: ProfileStatus { initialized }

    public static func serif(size: CGFloat, display: Bool = false, medium: Bool = false) -> Font {
        _ = initialized
        let cjkFallback = medium ? "PingFangSC-Medium" : "PingFangSC-Regular"
        let candidates: [String] = switch (display, medium) {
        case (true, true): serifDisplayMediumCandidates
        case (true, false): serifDisplayRegularCandidates
        case (false, true): serifTextMediumCandidates
        case (false, false): serifTextRegularCandidates
        }
        if let name = firstAvailable(candidates) {
            return compositeFont(primary: name, fallback: cjkFallback, size: size)
        }
        let systemSerif = NSFont.systemFont(ofSize: size, weight: medium ? .medium : .regular)
        let serifBase: String
        if let nyDesc = systemSerif.fontDescriptor.withDesign(.serif),
           let nyName = nyDesc.postscriptName,
           !nyName.isEmpty {
            serifBase = nyName
        } else {
            serifBase = medium ? "Georgia-Bold" : "Georgia"
        }
        return compositeFont(primary: serifBase, fallback: cjkFallback, size: size)
    }

    public static func sans(size: CGFloat, medium: Bool = false, bold: Bool = false) -> Font {
        _ = initialized
        let cjkFallback = bold ? "PingFangSC-Semibold" : (medium ? "PingFangSC-Medium" : "PingFangSC-Regular")
        let candidates = bold ? sansBoldCandidates : (medium ? sansMediumCandidates : sansRegularCandidates)
        if let name = firstAvailable(candidates) {
            return compositeFont(primary: name, fallback: cjkFallback, size: size)
        }
        let weight: Font.Weight = bold ? .bold : (medium ? .medium : .regular)
        return .system(size: size, weight: weight, design: .default)
    }

    public static func mono(size: CGFloat, medium: Bool = false) -> Font {
        _ = initialized
        let candidates = medium ? monoMediumCandidates : monoRegularCandidates
        if let name = firstAvailable(candidates) {
            return compositeFont(primary: name, fallback: "PingFangSC-Regular", size: size)
        }
        let weight: Font.Weight = medium ? .medium : .regular
        return .system(size: size, weight: weight, design: .monospaced)
    }

    private static func firstAvailable(_ names: [String]) -> String? {
        names.first { isFontAvailable($0) }
    }

    private static func isFontAvailable(_ postScriptName: String) -> Bool {
        let attrs: [CFString: Any] = [kCTFontNameAttribute: postScriptName]
        let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        let matched = CTFontDescriptorCreateMatchingFontDescriptor(desc, nil)
        guard let matched else { return false }
        let matchedName = CTFontDescriptorCopyAttribute(matched, kCTFontNameAttribute) as? String
        return matchedName == postScriptName
    }

    private static func compositeFont(primary: String, fallback: String, size: CGFloat) -> Font {
        let fallbackDesc = CTFontDescriptorCreateWithNameAndSize(fallback as CFString, size)
        let attrs: [CFString: Any] = [
            kCTFontNameAttribute: primary,
            kCTFontCascadeListAttribute: [fallbackDesc]
        ]
        let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        let ctFont = CTFontCreateWithFontDescriptor(desc, size, nil)
        return Font(ctFont)
    }
}
