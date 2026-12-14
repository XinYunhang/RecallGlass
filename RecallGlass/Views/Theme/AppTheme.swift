import SwiftUI
import UIKit

enum AppPalette {
    /// Global primary ink accent (#18181B in light, crisp white in dark)
    static let inkAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.969, green: 0.969, blue: 0.976, alpha: 1.0) // #F7F7F9
            : UIColor(red: 0.094, green: 0.094, blue: 0.106, alpha: 1.0) // #18181B
    })

    /// Pure default white canvas (#FFFFFF in light, deep neutral black in dark)
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.055, blue: 0.063, alpha: 1.0) // #0E0E10
            : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)       // #FFFFFF
    })

    /// Subtle cool-gray lower canvas for the sidebar behind the floating white main stage
    static let drawerCanvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.027, green: 0.027, blue: 0.035, alpha: 1.0) // #070709
            : UIColor(red: 0.945, green: 0.945, blue: 0.953, alpha: 1.0) // #F1F1F3
    })

    static let cardSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.102, green: 0.102, blue: 0.114, alpha: 1.0) // #1A1A1D
            : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)       // #FFFFFF
    })

    static let subtleSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.145, blue: 0.161, alpha: 1.0) // #252529
            : UIColor(red: 0.957, green: 0.957, blue: 0.961, alpha: 1.0) // #F4F4F5
    })

    static let hairline = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor(red: 0.094, green: 0.094, blue: 0.106, alpha: 0.08)
    })

    static let innerHighlight = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.white.withAlphaComponent(0.92)
    })

    static let inkCapsule = inkAccent

    static let inkCapsuleText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.094, green: 0.094, blue: 0.106, alpha: 1.0)
            : UIColor.white
    })

    /// Flomo-inspired desaturated Sage/Emerald green scale for daily heatmap
    static func sageLevel(for count: Int) -> Color {
        Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch count {
            case ...0:
                return dark
                    ? UIColor(red: 0.145, green: 0.149, blue: 0.161, alpha: 1.0)
                    : UIColor(red: 0.894, green: 0.894, blue: 0.906, alpha: 1.0) // #E4E4E7
            case 1:
                return dark
                    ? UIColor(red: 0.137, green: 0.239, blue: 0.184, alpha: 1.0)
                    : UIColor(red: 0.796, green: 0.898, blue: 0.831, alpha: 1.0) // #CBE5D4
            case 2:
                return dark
                    ? UIColor(red: 0.184, green: 0.369, blue: 0.267, alpha: 1.0)
                    : UIColor(red: 0.588, green: 0.812, blue: 0.686, alpha: 1.0) // #96CFAF
            case 3...4:
                return dark
                    ? UIColor(red: 0.247, green: 0.525, blue: 0.369, alpha: 1.0)
                    : UIColor(red: 0.365, green: 0.706, blue: 0.522, alpha: 1.0) // #5DB485
            default:
                return dark
                    ? UIColor(red: 0.341, green: 0.718, blue: 0.506, alpha: 1.0)
                    : UIColor(red: 0.196, green: 0.545, blue: 0.365, alpha: 1.0) // #328B5D
            }
        })
    }

    static func platformTint(for platform: SourcePlatform) -> Color {
        Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            switch platform {
            case .douyin:
                return dark
                    ? UIColor(red: 0.45, green: 0.75, blue: 0.82, alpha: 1.0)
                    : UIColor(red: 0.17, green: 0.48, blue: 0.55, alpha: 1.0)
            case .x:
                return dark
                    ? UIColor(red: 0.85, green: 0.85, blue: 0.87, alpha: 1.0)
                    : UIColor(red: 0.15, green: 0.15, blue: 0.17, alpha: 1.0)
            case .xiaohongshu:
                return dark
                    ? UIColor(red: 0.88, green: 0.49, blue: 0.49, alpha: 1.0)
                    : UIColor(red: 0.75, green: 0.29, blue: 0.29, alpha: 1.0)
            case .bilibili:
                return dark
                    ? UIColor(red: 0.86, green: 0.55, blue: 0.66, alpha: 1.0)
                    : UIColor(red: 0.72, green: 0.35, blue: 0.48, alpha: 1.0)
            case .github:
                return dark
                    ? UIColor(red: 0.76, green: 0.77, blue: 0.80, alpha: 1.0)
                    : UIColor(red: 0.26, green: 0.27, blue: 0.31, alpha: 1.0)
            case .heybox:
                return dark
                    ? UIColor(red: 0.62, green: 0.68, blue: 0.86, alpha: 1.0)
                    : UIColor(red: 0.31, green: 0.36, blue: 0.54, alpha: 1.0)
            case .coolapk:
                return dark
                    ? UIColor(red: 0.49, green: 0.78, blue: 0.61, alpha: 1.0)
                    : UIColor(red: 0.23, green: 0.48, blue: 0.34, alpha: 1.0)
            case .web:
                return dark
                    ? UIColor(red: 0.60, green: 0.71, blue: 0.82, alpha: 1.0)
                    : UIColor(red: 0.29, green: 0.40, blue: 0.50, alpha: 1.0)
            }
        })
    }
}

enum AppMetrics {
    static let cardOuterRadius: CGFloat = 20
    static let cardPadding: CGFloat = 8
    static let cardInnerRadius: CGFloat = cardOuterRadius - cardPadding
}

struct DotGridBackground: View {
    var body: some View {
        AppPalette.canvas
            .ignoresSafeArea()
    }
}

struct PlatformBadge: View {
    let platform: SourcePlatform

    var body: some View {
        let tint = AppPalette.platformTint(for: platform)
        HStack(spacing: 3) {
            Image(systemName: platform.systemIcon)
                .font(.system(size: 9, weight: .semibold))
            Text(platform.displayName)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2.5)
        .background(tint.opacity(0.11), in: Capsule())
    }
}

struct CardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.972 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.45), trigger: configuration.isPressed) { _, pressed in
                pressed
            }
    }
}
