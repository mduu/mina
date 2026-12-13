import SwiftUI

/// One of Mina's themes (`specs/ux_design.md` §3.1). The raw value is the `theme:` key in `mina.md`.
public enum MinaTheme: String, CaseIterable, Sendable, Identifiable {
    case terracotta
    case amber
    case gold

    /// The theme used when none is set.
    public static let `default`: MinaTheme = .terracotta

    public var id: String { rawValue }

    /// The name shown to the user.
    public var displayName: String {
        switch self {
        case .terracotta: String(localized: "Terracotta", comment: "Theme name")
        case .amber: String(localized: "Amber", comment: "Theme name")
        case .gold: String(localized: "Gold", comment: "Theme name")
        }
    }

    /// The metallic fill of the theme, if it has one.
    public var fill: ThemeFill? {
        switch self {
        case .gold: .gold
        case .terracotta, .amber: nil
        }
    }

    /// The raw token values for an appearance.
    public func hexValues(for colorScheme: ColorScheme) -> ThemeHexValues {
        let isDark = colorScheme == .dark
        switch self {
        case .terracotta: return isDark ? .terracottaDark : .terracottaLight
        case .amber: return isDark ? .amberDark : .amberLight
        case .gold: return isDark ? .goldDark : .goldLight
        }
    }

    /// The palette of the theme for an appearance.
    public func palette(for colorScheme: ColorScheme) -> ThemePalette {
        ThemePalette(hex: hexValues(for: colorScheme), colorScheme: colorScheme, fill: fill)
    }
}

/// A metallic gradient that replaces the flat colour of the selected sidebar row, sidebar badges and primary buttons.
public struct ThemeFill: Sendable, Equatable {
    /// The gradient stops as `#RRGGBB`.
    public let gradientHex: [String]
    /// The gradient angle in degrees, CSS convention (0 = to top, 90 = to right, 135 = to bottom right).
    public let angle: Double
    /// The text colour on the fill as `#RRGGBB`.
    public let textHex: String

    /// The fill as a SwiftUI gradient.
    public var gradient: LinearGradient {
        let radians = angle * .pi / 180
        let dx = sin(radians) / 2
        let dy = -cos(radians) / 2
        return LinearGradient(
            colors: gradientHex.map { Color(hexOrClear: $0) },
            startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy),
            endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy)
        )
    }

    /// The text colour on the fill.
    public var text: Color { Color(hexOrClear: textHex) }
}

/// Status colours shared by all themes (`specs/ux_design.md` §3.6).
public enum StatusColor: CaseIterable, Sendable {
    case warning
    case critical

    /// The colour as `#RRGGBB` for an appearance.
    public func hex(for colorScheme: ColorScheme) -> String {
        let isDark = colorScheme == .dark
        switch self {
        case .warning: return isDark ? "#F5A23D" : "#E8891C"
        case .critical: return isDark ? "#F06262" : "#D93A3A"
        }
    }

    /// The colour for an appearance.
    public func color(for colorScheme: ColorScheme) -> Color {
        Color(hexOrClear: hex(for: colorScheme))
    }
}

extension ThemePalette {
    /// The theme's metallic fill gradient, or `nil` if the theme has none.
    public var fill: LinearGradient? { themeFill?.gradient }

    /// The text colour on the metallic fill, or `nil` if the theme has none.
    public var fillText: Color? { themeFill?.text }

    /// Background of the selected sidebar row: the metallic fill, else `sbSel`.
    public var selectionFill: AnyShapeStyle { fill.map(AnyShapeStyle.init) ?? AnyShapeStyle(sbSel) }

    /// Background of sidebar badges: the metallic fill, else `sbBadge`.
    public var badgeFill: AnyShapeStyle { fill.map(AnyShapeStyle.init) ?? AnyShapeStyle(sbBadge) }

    /// Background of primary buttons: the metallic fill, else `primary`.
    public var buttonFill: AnyShapeStyle { fill.map(AnyShapeStyle.init) ?? AnyShapeStyle(primary) }

    /// Text on primary buttons: the fill's text colour, else `onPrimary`.
    public var buttonText: Color { fillText ?? onPrimary }
}
