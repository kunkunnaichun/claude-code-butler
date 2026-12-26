// Pizzinu NoteColor.swift (MIT): palette only, without localized catalog.
import Foundation
public enum GraphicMode: Sendable { case realistic, minimal }
public struct NotePalette: Equatable, Sendable {
    /// Colore richiesto dall'utente (usato per l'anteprima e per le liste).
    public let base: StickyColor
    /// Superficie in alto (più luminosa).
    public let surfaceTop: StickyColor
    /// Superficie in basso.
    public let surfaceBottom: StickyColor
    /// Bordo della carta.
    public let edge: StickyColor
    /// Linea di piega (sottile illuminazione).
    public let crease: StickyColor
    /// Faccia visibile del risvolto (il rovescio della carta): leggermente più scura.
    public let flapFront: StickyColor
    /// Ombra proiettata dal risvolto sulla carta.
    public let flapShadow: StickyColor
    /// Colore dell'ombra della carta.
    public let shadow: StickyColor
    /// Testo principale.
    public let text: StickyColor
    /// Testo secondario (date, stato).
    public let secondaryText: StickyColor
    /// Colore dei segni di spunta.
    public let accent: StickyColor
    /// Modalità grafica adottata.
    public let mode: GraphicMode

    /// Costruisce la palette a partire da un colore e da una modalità grafica.
    /// - Parameter ink: colore del testo scelto per la nota; `nil` usa
    ///   l'inchiostro predefinito (grafite, o avorio sulle carte scure).
    ///   I comandi e le scritte secondarie restano nel colore predefinito.
    public static func make(base: StickyColor, mode: GraphicMode, ink: StickyColor? = nil) -> NotePalette {
        switch mode {
        case .realistic:
            let top = base.adjustingBrightness(by: 0.055).adjustingSaturation(by: -0.02)
            let bottom = base.adjustingBrightness(by: -0.055).adjustingSaturation(by: 0.03)
            let edge = base.adjustingBrightness(by: -0.22).adjustingSaturation(by: 0.10)
            let crease = base.adjustingBrightness(by: 0.26).adjustingSaturation(by: -0.30)
            let flapFront = base.adjustingBrightness(by: -0.13).adjustingSaturation(by: 0.05)
            let flapShadow = base.adjustingBrightness(by: -0.38).withAlpha(0.30)
            return NotePalette(base: base,
                               surfaceTop: top,
                               surfaceBottom: bottom,
                               edge: edge,
                               crease: crease,
                               flapFront: flapFront,
                               flapShadow: flapShadow,
                               shadow: StickyColor.black.withAlpha(0.20),
                               text: ink ?? readableText(on: base),
                               secondaryText: readableText(on: base).withAlpha(0.62),
                               accent: accentColor(on: base),
                               mode: mode)
        case .minimal:
            let top = base.adjustingBrightness(by: 0.018)
            let bottom = base.adjustingBrightness(by: -0.018)
            let edge = base.adjustingBrightness(by: -0.12).adjustingSaturation(by: 0.04)
            let crease = base.adjustingBrightness(by: 0.16)
            let flapFront = base.adjustingBrightness(by: -0.07)
            return NotePalette(base: base,
                               surfaceTop: top,
                               surfaceBottom: bottom,
                               edge: edge,
                               crease: crease,
                               flapFront: flapFront,
                               flapShadow: base.adjustingBrightness(by: -0.24).withAlpha(0.18),
                               shadow: StickyColor.black.withAlpha(0.10),
                               text: ink ?? readableText(on: base),
                               secondaryText: readableText(on: base).withAlpha(0.60),
                               accent: accentColor(on: base),
                               mode: mode)
        }
    }

    /// Sceglie un colore del testo leggibile sulla superficie data, preferendo
    /// il grigio scuro (grafite) oppure l'avorio.
    public static func readableText(on surface: StickyColor) -> StickyColor {
        let dark = StickyColor(hex: "#3B3A38")!
        let light = StickyColor(red: 0.976, green: 0.973, blue: 0.960)  // #F9F8F5
        return surface.contrastRatio(with: dark) >= surface.contrastRatio(with: light) ? dark : light
    }

    static func accentColor(on surface: StickyColor) -> StickyColor {
        let text = readableText(on: surface)
        return text.withAlpha(0.72)
    }

    /// Rapporto di contrasto fra testo e superficie media.
    public var textContrastRatio: Double {
        let average = surfaceTop.blended(with: surfaceBottom, amount: 0.5)
        return average.contrastRatio(with: text)
    }

    /// `true` se il contrasto è sotto la soglia di leggibilità AA per testo normale.
    public var hasLowContrast: Bool { textContrastRatio < 4.5 }
}
