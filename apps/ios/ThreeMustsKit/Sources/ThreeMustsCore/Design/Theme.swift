import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Single source of truth for 3Musts colours, typography, shapes, depth, and motion tokens.
public enum Theme {
    // MARK: - Colours
    public enum Colors {
        /// Stretch: clay #E0714F (light) / #F08A6A (dark)
        public static let stretch = adaptiveColor(light: 0xE0714F, dark: 0xF08A6A)
        /// Meditate: dusk indigo #5B5BD6 (light) / #8B8BFF (dark)
        public static let meditate = adaptiveColor(light: 0x5B5BD6, dark: 0x8B8BFF)
        /// Move: fresh green #2FA36B (light) / #45C98A (dark)
        public static let move = adaptiveColor(light: 0x2FA36B, dark: 0x45C98A)

        /// Move block tints: legs #2FA36B, core #1E8C8C, upper #6BAA2E (brightened in dark mode)
        public static let legs = adaptiveColor(light: 0x2FA36B, dark: 0x45C98A)
        public static let core = adaptiveColor(light: 0x1E8C8C, dark: 0x35BABA)
        public static let upper = adaptiveColor(light: 0x6BAA2E, dark: 0x87CC45)

        /// Higher-contrast text tints for small labels on 15% tinted pill backgrounds
        public static let legsText = adaptiveColor(light: 0x1D7B4E, dark: 0x6AE0A8)
        public static let coreText = adaptiveColor(light: 0x136A6A, dark: 0x5AD6D6)
        public static let upperText = adaptiveColor(light: 0x4B7C1B, dark: 0xA4E265)

        /// Background: warm paper #F7F4EF / ink #0E0F12
        public static let background = adaptiveColor(light: 0xF7F4EF, dark: 0x0E0F12)
        /// Surface: #FFFFFF / #1A1C21
        public static let surface = adaptiveColor(light: 0xFFFFFF, dark: 0x1A1C21)
        /// Subtle elevated surface for nested pills/tiles
        public static let surfaceSubtle = adaptiveColor(light: 0xF2EEE7, dark: 0x23262D)

        /// Primary ink text
        public static let primaryText = adaptiveColor(light: 0x171614, dark: 0xF5F3EE)
        /// Secondary text: #6B6760 / #A09B93
        public static let secondaryText = adaptiveColor(light: 0x6B6760, dark: 0xA09B93)

        /// Streak: amber flame #F5A524
        public static let streak = adaptiveColor(light: 0xF5A524, dark: 0xF5A524)
        /// Amber text on light surfaces
        public static let streakText = adaptiveColor(light: 0xA66600, dark: 0xF8B84E)

        /// Fixed dark-mode player backgrounds
        public static let playerBackground = Color(hex: 0x0E0F12)
        public static let playerSurface = Color(hex: 0x1A1C21)
        public static let meditationNightTop = Color(hex: 0x14152E)
        public static let meditationNightBottom = Color(hex: 0x0B0C16)

        public static func color(for must: Must) -> Color {
            switch must {
            case .stretch: return stretch
            case .meditate: return meditate
            case .move: return move
            }
        }

        public static func color(for block: Block) -> Color {
            switch block {
            case .legs: return legs
            case .core: return core
            case .upper: return upper
            }
        }

        public static func textColor(for block: Block) -> Color {
            switch block {
            case .legs: return legsText
            case .core: return coreText
            case .upper: return upperText
            }
        }
    }

    // MARK: - Spacing & Shape
    public enum Spacing {
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 12
        public static let lg: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
    }

    public enum Radius {
        public static let card: CGFloat = 28
        public static let button: CGFloat = 18
        public static let tile: CGFloat = 20
    }

    // MARK: - Typography
    public enum Typography {
        public static func heroNumber(size: CGFloat = 56) -> Font {
            .system(size: size, weight: .bold, design: .rounded)
        }

        public static var screenTitle: Font {
            .system(.largeTitle, design: .rounded, weight: .bold)
        }

        public static var title: Font {
            .system(.title, design: .rounded, weight: .bold)
        }

        public static var cardTitle: Font {
            .system(.title3, design: .rounded, weight: .semibold)
        }

        public static var body: Font {
            .system(.body, design: .default)
        }

        public static var roundedBody: Font {
            .system(.body, design: .rounded, weight: .medium)
        }

        public static var caption: Font {
            .system(.footnote, design: .rounded, weight: .medium)
        }
    }

    // MARK: - Symbols
    public enum Symbols {
        public static let stretch = "figure.flexibility"
        public static let meditate = "brain.head.profile"
        public static let move = "figure.strengthtraining.functional"
        public static let streak = "flame.fill"
    }

    // MARK: - Motion
    public enum Motion {
        public static func ringAnimation(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .snappy(duration: 0.42, extraBounce: 0.08)
        }

        public static func bouncy(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : .bouncy(duration: 0.45)
        }
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

private func adaptiveColor(light: UInt32, dark: UInt32) -> Color {
    #if os(iOS) || os(tvOS) || os(visionOS)
    return Color(UIColor { traits in
        let hex = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    })
    #elseif os(watchOS)
    return Color(hex: dark)
    #elseif canImport(AppKit)
    return Color(NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let hex = isDark ? dark : light
        return NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    })
    #else
    return Color(hex: light)
    #endif
}

// MARK: - Surface Card Modifier

public struct ThreeMustsCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var background: Color
    var padding: CGFloat

    public init(background: Color = Theme.Colors.surface, padding: CGFloat = Theme.Spacing.lg) {
        self.background = background
        self.padding = padding
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.06) : Color.clear,
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            )
            .shadow(
                color: colorScheme == .dark ? .clear : Color.black.opacity(0.06),
                radius: colorScheme == .dark ? 0 : 12,
                x: 0,
                y: colorScheme == .dark ? 0 : 8
            )
    }
}

public extension View {
    func threeMustsCard(
        background: Color = Theme.Colors.surface,
        padding: CGFloat = Theme.Spacing.lg
    ) -> some View {
        modifier(ThreeMustsCardModifier(background: background, padding: padding))
    }

    func roundedDigits() -> some View {
        self
            .fontDesign(.rounded)
            .monospacedDigit()
    }
}
