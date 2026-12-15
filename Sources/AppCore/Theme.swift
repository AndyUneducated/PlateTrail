import Foundation

/// A colour as plain numbers, so themes can be defined and checked without any UI framework.
public struct RGB: Sendable, Equatable, Codable {
    public var red: Double, green: Double, blue: Double

    public init(_ hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    /// Relative luminance as WCAG defines it.
    public var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio, 1...21.
    public func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Every colour the interface uses, by role. Screens never name a colour directly.
public struct Theme: Sendable, Equatable {
    /// Behind everything.
    public var background: RGB
    /// Cards, bars and the panel over the camera.
    public var panel: RGB
    public var primaryText: RGB
    public var secondaryText: RGB
    /// The one colour that means "this app": counters, the confirmed plate, the main button.
    public var accent: RGB
    /// Text drawn on top of the accent colour.
    public var onAccent: RGB
    /// The outline drawn around a plate in the camera picture.
    public var outline: RGB
    /// A thin edge under the outline so it shows against any road.
    public var outlineEdge: RGB
    public var warning: RGB
}

public enum Palette: String, CaseIterable, Identifiable, Sendable, Codable {
    case amber, signal, plate, ember, graphite

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .amber: "Amber"
        case .signal: "Signal"
        case .plate: "Plate"
        case .ember: "Ember"
        case .graphite: "Graphite"
        }
    }

    public func theme(dark: Bool) -> Theme {
        switch (self, dark) {
        case (.amber, true):
            Theme(background: RGB(0x0E0D0B), panel: RGB(0x1D1A14), primaryText: RGB(0xF4EDE0), secondaryText: RGB(0xA89F8E),
                  accent: RGB(0xFFB000), onAccent: RGB(0x1A1200), outline: RGB(0xFFB000), outlineEdge: RGB(0x1A1200), warning: RGB(0xFF7A59))
        case (.amber, false):
            Theme(background: RGB(0xF7F2E8), panel: RGB(0xFFFFFF), primaryText: RGB(0x241C0C), secondaryText: RGB(0x6B5F49),
                  accent: RGB(0x8A5800), onAccent: RGB(0xFFFFFF), outline: RGB(0xFFB000), outlineEdge: RGB(0x1A1200), warning: RGB(0xB3341A))
        case (.signal, true):
            Theme(background: RGB(0x06100F), panel: RGB(0x0E1F1C), primaryText: RGB(0xE6FFF8), secondaryText: RGB(0x8FB0A8),
                  accent: RGB(0x3DF5C6), onAccent: RGB(0x00241B), outline: RGB(0x3DF5C6), outlineEdge: RGB(0x00241B), warning: RGB(0xFF8A65))
        case (.signal, false):
            Theme(background: RGB(0xEEF7F4), panel: RGB(0xFFFFFF), primaryText: RGB(0x0B2A24), secondaryText: RGB(0x4A6A63),
                  accent: RGB(0x00695A), onAccent: RGB(0xFFFFFF), outline: RGB(0x3DF5C6), outlineEdge: RGB(0x00241B), warning: RGB(0xB3341A))
        case (.plate, true):
            Theme(background: RGB(0x0B1020), panel: RGB(0x161D33), primaryText: RGB(0xEEF2FF), secondaryText: RGB(0x9AA5C4),
                  accent: RGB(0x8FB0FF), onAccent: RGB(0x0A1433), outline: RGB(0xFFFFFF), outlineEdge: RGB(0x0A1433), warning: RGB(0xFF8A80))
        case (.plate, false):
            Theme(background: RGB(0xF3F0E8), panel: RGB(0xFFFFFF), primaryText: RGB(0x1B2A4A), secondaryText: RGB(0x5B6478),
                  accent: RGB(0x1F4FD8), onAccent: RGB(0xFFFFFF), outline: RGB(0xFFFFFF), outlineEdge: RGB(0x0A1433), warning: RGB(0xB3261E))
        case (.ember, true):
            Theme(background: RGB(0x100808), panel: RGB(0x1F1010), primaryText: RGB(0xFFE9E5), secondaryText: RGB(0xBF9A94),
                  accent: RGB(0xFF6B5E), onAccent: RGB(0x2B0400), outline: RGB(0xFF6B5E), outlineEdge: RGB(0x2B0400), warning: RGB(0xFFC04D))
        case (.ember, false):
            Theme(background: RGB(0xFAF1EF), panel: RGB(0xFFFFFF), primaryText: RGB(0x3A100B), secondaryText: RGB(0x7A5650),
                  accent: RGB(0xA3241A), onAccent: RGB(0xFFFFFF), outline: RGB(0xFF6B5E), outlineEdge: RGB(0x2B0400), warning: RGB(0x8A5800))
        case (.graphite, true):
            Theme(background: RGB(0x0C0C0D), panel: RGB(0x1A1A1C), primaryText: RGB(0xF2F2F2), secondaryText: RGB(0xA3A3A8),
                  accent: RGB(0xF2F2F2), onAccent: RGB(0x111111), outline: RGB(0xFFFFFF), outlineEdge: RGB(0x111111), warning: RGB(0xFF8A65))
        case (.graphite, false):
            Theme(background: RGB(0xF4F4F5), panel: RGB(0xFFFFFF), primaryText: RGB(0x1A1A1A), secondaryText: RGB(0x5C5C61),
                  accent: RGB(0x1A1A1A), onAccent: RGB(0xFFFFFF), outline: RGB(0xFFFFFF), outlineEdge: RGB(0x111111), warning: RGB(0xB3341A))
        }
    }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case system, light, dark
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .system: "Match system"
        case .light: "Always light"
        case .dark: "Always dark"
        }
    }
}
