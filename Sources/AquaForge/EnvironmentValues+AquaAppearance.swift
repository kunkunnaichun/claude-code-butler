import SwiftUI

// AquaForge 2026.3: equivalent of @Entry on command-line Swift toolchains.
private struct AquaAppearanceKey: EnvironmentKey {
    static let defaultValue = AquaAppearance.blue
}

extension EnvironmentValues {
    public var aquaAppearance: AquaAppearance {
        get { self[AquaAppearanceKey.self] }
        set { self[AquaAppearanceKey.self] = newValue }
    }
}
