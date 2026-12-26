import AppKit
import ButlerCore
import ButlerDesignSystem
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let butlerTheme = UTType(exportedAs: "io.github.claudecodebutler.theme", conformingTo: .json)
}

enum ThemeIssue: LocalizedError {
    case invalid, tooLarge, duplicate, notFound, active, unsupported
    var errorDescription: String? {
        switch self {
        case .invalid: L("材质格式有误，请检查名称、颜色和参数范围。", "Check the theme name, colors and parameter ranges.")
        case .tooLarge: L("材质包不能超过 64 KB。", "Theme files must be 64 KB or smaller.")
        case .duplicate: L("已有同名材质，请换个名字。", "A theme with that name already exists.")
        case .notFound: L("材质不存在。", "Theme not found.")
        case .active: L("请先应用其他外观。", "Apply another theme first.")
        case .unsupported: L("暂不支持此材质包版本。", "This theme version is unsupported.")
        }
    }
}

/// The portable file contains no local library IDs or account preferences.
struct ThemePackage: Codable, Equatable, Sendable {
    var schemaVersion = 1
    var name: String
    var author = ""
    var base: PanelAppearance
    var tint = "#335977"
    var accent = "#79CEEF"
    var strength = 35
    var radius = 16
    var border = 30
    var texture: MaterialFinish.Texture = .plain

    var layout: DashboardLayout?

    static let byteLimit = 65536
    static func decode(_ data: Data) throws -> Self {
        guard data.count <= byteLimit else { throw ThemeIssue.tooLarge }
        let allowed: Set<String> = ["schemaVersion", "name", "author", "base", "tint", "accent", "strength", "radius", "border", "texture"]
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let item = try? JSONDecoder().decode(Self.self, from: data),
              Set(object.keys) == (item.layout == nil ? allowed : allowed.union(["layout"])) else {
            throw ThemeIssue.invalid
        }
        if item.layout != nil {
            guard let layout = object["layout"] as? [String: Any],
                  Set(layout.keys) == ["terminal", "desktop", "paired", "gap", "native"] else { throw ThemeIssue.invalid }
        }
        try item.validate()
        return item
    }

    static func read(_ url: URL) throws -> Self {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ThemeIssue.invalid
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try decode(handle.read(upToCount: byteLimit + 1) ?? Data())
    }

    func validate() throws {
        guard schemaVersion == (layout == nil ? 1 : 2) else { throw ThemeIssue.unsupported }
        try layout?.validate()
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines),
              [name, author].allSatisfy({ $0.count <= 48 && $0.utf8.count <= 256 && $0.rangeOfCharacter(from: .controlCharacters) == nil }),
              !name.hasPrefix("."), name.utf8.count <= 220,
              [name, author].allSatisfy({ $0.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:<>").union(.newlines)) == nil }),
              [tint, accent].allSatisfy({ $0.utf8.count == 7 && $0.hasPrefix("#") && $0.dropFirst().allSatisfy { $0.isHexDigit && $0.isASCII } }),
              (0...80).contains(strength), (0...24).contains(radius), (0...100).contains(border) else {
            throw ThemeIssue.invalid
        }
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func color(_ hex: String, dark: Bool? = nil) -> Color {
        let raw = Int(hex.dropFirst(), radix: 16) ?? 0
        var rgb = [16, 8, 0].map { Double((raw >> $0) & 255) / 255 }
        if let dark {
            // Bound luminance on the appropriate side of the foreground.
            let luma = rgb[0] * 0.213 + rgb[1] * 0.715 + rgb[2] * 0.072
            if dark && luma < 0.64 {
                rgb = rgb.map { $0 + (1 - $0) * (0.64 - luma) / (1 - luma) }
            } else if !dark && luma > 0.36 {
                rgb = rgb.map { $0 * 0.36 / luma }
            }
        }
        return Color(red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    func finish(system: ColorScheme) -> MaterialFinish {
        let dark = base.scheme(system: system) == .dark
        return MaterialFinish(tint: Self.color(tint, dark: !dark), accent: Self.color(accent, dark: dark),
                              strength: Double(strength) / 100, radius: CGFloat(radius),
                              border: Double(border) / 100, texture: texture)
    }
}

struct SavedTheme: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    var package: ThemePackage
}
