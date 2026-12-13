import SwiftUI
import UIKit
import ImageIO

enum SwissEditorialPalette {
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

    static let persimmon = Color(red: 0.933, green: 0.392, blue: 0.180) // #EE642E

    static let klein = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.357, green: 0.545, blue: 1.0, alpha: 1.0)   // #5B8BFF
            : UIColor(red: 0.141, green: 0.329, blue: 0.878, alpha: 1.0) // #2454E0
    })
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

struct LiquidHeaderBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            SwissEditorialPalette.canvas
                .ignoresSafeArea()

            Image(uiImage: colorScheme == .dark ? DotGridTileCache.darkTile : DotGridTileCache.lightTile)
                .resizable(resizingMode: .tile)
                .ignoresSafeArea()
        }
    }
}

struct ProgressiveBlurTopHeader<Content: View>: View {
    var extraTopPadding: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                LinearGradient(
                    colors: [
                        SwissEditorialPalette.canvas.opacity(0.76),
                        SwissEditorialPalette.canvas.opacity(0.42),
                        SwissEditorialPalette.canvas.opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.58),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            content()
                .padding(.horizontal, 16)
                .padding(.top, 6 + extraTopPadding)
                .padding(.bottom, 14)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

final class ImageMemoryCache: @unchecked Sendable {
    static let shared = ImageMemoryCache()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 140
        c.totalCostLimit = 90 * 1024 * 1024
        return c
    }()

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ image: UIImage, forKey key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: max(cost, 1))
    }

    func warmUpSync(localPath: String?, maxPixelSize: CGFloat) {
        guard let localPath, !localPath.isEmpty else { return }
        let key = "\(localPath)#\(Int(maxPixelSize))"
        if image(forKey: key) != nil { return }
        guard let fileURL = AppGroupConfig.resolveMediaURL(relativePath: localPath),
              let decoded = Self.decodeDownsampled(url: fileURL, maxPixelSize: maxPixelSize) else {
            return
        }
        setImage(decoded, forKey: key)
    }

    nonisolated static func decodeDownsampled(url: URL, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return UIImage(contentsOfFile: url.path)
        }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 128)
        ] as CFDictionary
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(contentsOfFile: url.path)
    }
}

struct CachedLocalImage: View {
    let localPath: String?
    let remoteURL: String?
    var contentMode: ContentMode = .fill
    var maxPixelSize: CGFloat = 640

    @State private var loadedImage: UIImage?

    private var cacheKey: String {
        "\(localPath ?? "")#\(Int(maxPixelSize))"
    }

    var body: some View {
        let cached = (localPath?.isEmpty == false) ? ImageMemoryCache.shared.image(forKey: cacheKey) : nil
        Group {
            if let displayImage = loadedImage ?? cached {
                Image(uiImage: displayImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if let remoteURL, let url = URL(string: remoteURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: contentMode)
                    case .failure:
                        placeholder
                    default:
                        placeholder.overlay {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
            } else {
                placeholder
            }
        }
        .task(id: "\(cacheKey)|\(remoteURL ?? "")") {
            await loadLocalIfNeeded()
        }
    }

    private var placeholder: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.12))
            .overlay {
                Image(systemName: "photo")
                    .font(.title3)
                    .foregroundStyle(.secondary.opacity(0.45))
            }
    }

    private func loadLocalIfNeeded() async {
        guard loadedImage == nil,
              let localPath, !localPath.isEmpty else {
            return
        }
        let key = cacheKey
        if let cached = ImageMemoryCache.shared.image(forKey: key) {
            loadedImage = cached
            return
        }
        guard let fileURL = AppGroupConfig.resolveMediaURL(relativePath: localPath) else {
            return
        }
        let targetMax = maxPixelSize
        let decoded = await Task.detached(priority: .userInitiated) {
            ImageMemoryCache.decodeDownsampled(url: fileURL, maxPixelSize: targetMax)
        }.value
        if let decoded {
            ImageMemoryCache.shared.setImage(decoded, forKey: key)
            loadedImage = decoded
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

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        if cleaned.count == 6 {
            (r, g, b) = (int >> 16, (int >> 8) & 0xFF, int & 0xFF)
        } else {
            (r, g, b) = (14, 165, 233)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
