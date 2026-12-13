import SwiftUI
import UIKit

enum AppPalette {
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.051, green: 0.059, blue: 0.075, alpha: 1.0) // #0D0F13
            : UIColor(red: 0.969, green: 0.969, blue: 0.961, alpha: 1.0) // #F7F7F5
    })

    static let cardSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.098, blue: 0.125, alpha: 1.0) // #161920
            : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)       // #FFFFFF
    })

    static let subtleSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.122, green: 0.137, blue: 0.173, alpha: 1.0) // #1F232C
            : UIColor(red: 0.945, green: 0.945, blue: 0.937, alpha: 1.0) // #F1F1EF
    })

    static let hairline = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.11)
            : UIColor(red: 0.078, green: 0.090, blue: 0.106, alpha: 0.09)
    })

    static let inkCapsule = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.961, green: 0.965, blue: 0.973, alpha: 1.0) // #F5F6F8
            : UIColor(red: 0.078, green: 0.090, blue: 0.106, alpha: 1.0) // #14171B
    })

    static let inkCapsuleText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.078, green: 0.090, blue: 0.106, alpha: 1.0)
            : UIColor.white
    })
}

enum AppMetrics {
    static let cardOuterRadius: CGFloat = 20
    static let cardPadding: CGFloat = 8
    static let cardInnerRadius: CGFloat = cardOuterRadius - cardPadding

    static let bentoOuterRadius: CGFloat = 22
    static let bentoPadding: CGFloat = 8
    static let bentoInnerRadius: CGFloat = bentoOuterRadius - bentoPadding
}

private enum DotGridTileCache {
    static let lightTile: UIImage = makeTile(
        dotColor: UIColor(red: 0.078, green: 0.090, blue: 0.106, alpha: 0.085)
    )
    static let darkTile: UIImage = makeTile(
        dotColor: UIColor.white.withAlphaComponent(0.065)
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
        HStack(spacing: 3) {
            Image(systemName: platform.systemIcon)
                .font(.system(size: 9, weight: .semibold))
            Text(platform.displayName)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(tintColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(tintColor.opacity(0.12), in: Capsule())
    }

    private var tintColor: Color {
        switch platform {
        case .douyin: return .cyan
        case .x: return .primary
        case .xiaohongshu: return .red
        case .bilibili: return .pink
        case .github: return .primary
        case .heybox: return .indigo
        case .coolapk: return .green
        case .web: return .blue
        }
    }
}
