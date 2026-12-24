import SwiftUI

/// Both clients inherit the same material, independent of their selected models.
public enum PanelAppearance: String, Codable, CaseIterable, Sendable {
    case liquid, classic

    public var title: String {
        switch self {
        case .liquid: "液态玻璃"
        case .classic: "经典黑底"
        }
    }

    // The lighter surface leaves the backdrop detail for the individual lenses.
    public var materialOpacity: CGFloat { self == .liquid ? 0.30 : 1 }
    public var routeHeight: CGFloat { self == .liquid ? 45 : 35 }
    public var columnGap: CGFloat { self == .liquid ? 16 : 8 }
    public var rowGap: CGFloat { self == .liquid ? 12 : 7 }
    public var routeInsets: EdgeInsets {
        self == .liquid
            ? EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20)
            : EdgeInsets()
    }
}

private struct PanelAppearanceKey: EnvironmentKey {
    static let defaultValue = PanelAppearance.liquid
}

public extension EnvironmentValues {
    var panelAppearance: PanelAppearance {
        get { self[PanelAppearanceKey.self] }
        set { self[PanelAppearanceKey.self] = newValue }
    }
}

/// Warm editorial palette centralized in one place.
public struct ThemePalette: Sendable {
    public static let `default` = ThemePalette()

    public let parchment = Color(red: 0.980, green: 0.976, blue: 0.961) // #FAF9F5
    public let cream = Color(red: 0.941, green: 0.933, blue: 0.902)     // #F0EEE6
    public let kraft = Color(red: 0.890, green: 0.855, blue: 0.800)     // #E3DACC
    public let warmInk = Color(red: 0.078, green: 0.078, blue: 0.075)   // #141413
    public let espresso = Color(red: 0.149, green: 0.149, blue: 0.141)  // #262624
    public let terracotta = Color(red: 0.851, green: 0.467, blue: 0.341)// #D97757

    public let stone = Color(red: 0.420, green: 0.412, blue: 0.388)
    public let restricted = Color(red: 0.639, green: 0.290, blue: 0.208)

    public var primaryText: Color { parchment }
    public var secondaryText: Color { parchment.opacity(0.84) }
    public var tertiaryText: Color { parchment.opacity(0.62) }
    public var subtleRule: Color { .white.opacity(0.14) }

    public var cardTint: Color {
        Color(red: 0.36, green: 0.17, blue: 0.12).opacity(0.56)
    }

    public func liquidCardTint(increasedContrast: Bool) -> Color {
        Color(red: 0.24, green: 0.105, blue: 0.055).opacity(increasedContrast ? 0.66 : 0.38)
    }

    public var trendTint: Color {
        Color(red: 0.28, green: 0.19, blue: 0.14).opacity(0.56)
    }

    public var modelsTint: Color {
        Color(red: 0.33, green: 0.22, blue: 0.14).opacity(0.56)
    }

    public var sessionsTint: Color {
        Color(red: 0.39, green: 0.24, blue: 0.12).opacity(0.56)
    }

    /// Blended warm glass tint for the fused Usage + Models + Sessions settings surface.
    public var settingsTint: Color {
        Color(red: 0.30, green: 0.19, blue: 0.12).opacity(0.68)
    }

    public func tileGlassTint(hovering: Bool) -> Color {
        Color.black.opacity(hovering ? 0.14 : 0.24)
    }

    public init() {}
}
