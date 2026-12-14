import SwiftUI
import UIKit

enum AppPalette {
    /// Global primary ink accent (#18181B in light, warm alabaster in dark)
    static let inkAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.957, green: 0.953, blue: 0.941, alpha: 1.0) // #F4F3F0
            : UIColor(red: 0.094, green: 0.094, blue: 0.106, alpha: 1.0) // #18181B
    })

    /// Warm paper canvas (#F7F5F0 in light, matte obsidian in dark)
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.067, green: 0.067, blue: 0.075, alpha: 1.0) // #111113
            : UIColor(red: 0.969, green: 0.961, blue: 0.941, alpha: 1.0) // #F7F5F0
    })

    static let cardSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.106, green: 0.106, blue: 0.118, alpha: 1.0) // #1B1B1E
            : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)       // #FFFFFF
    })

    static let subtleSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.145, blue: 0.161, alpha: 1.0) // #252529
            : UIColor(red: 0.941, green: 0.929, blue: 0.902, alpha: 1.0) // #F0EDE6
    })

    static let hairline = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor(red: 0.094, green: 0.094, blue: 0.106, alpha: 0.08)
    })

    static let innerHighlight = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.white.withAlphaComponent(0.88)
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
                    : UIColor(red: 0.922, green: 0.914, blue: 0.890, alpha: 1.0) // #EBE9E3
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

private enum DotGridTileCache {
    static let lightTile: UIImage = makeTile(
        dotColor: UIColor(red: 0.094, green: 0.094, blue: 0.106, alpha: 0.075)
    )
    static let darkTile: UIImage = makeTile(
        dotColor: UIColor.white.withAlphaComponent(0.06)
    )

    private static func makeTile(dotColor: UIColor) -> UIImage {
        let size = CGSize(width: 20, height: 20)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            dotColor.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 9.3, y: 9.3, width: 1.4, height: 1.4))
        }
    }
}

struct DotGridBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            AppPalette.canvas
                .ignoresSafeArea()

            Image(uiImage: colorScheme == .dark ? DotGridTileCache.darkTile : DotGridTileCache.lightTile)
                .resizable(resizingMode: .tile)
                .ignoresSafeArea()
        }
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
