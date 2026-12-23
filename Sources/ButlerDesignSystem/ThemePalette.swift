import SwiftUI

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
        Color.white.opacity(hovering ? 0.14 : 0.065)
    }

    public init() {}
}
