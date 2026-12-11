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

struct LiquidHeaderBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            SwissEditorialPalette.canvas
                .ignoresSafeArea()

            Canvas { context, size in
                let step: CGFloat = 20
                let dotColor = colorScheme == .dark
                    ? Color.white.opacity(0.065)
                    : Color(red: 0.078, green: 0.090, blue: 0.106).opacity(0.085)

                var y: CGFloat = 10
                while y < size.height {
                    var x: CGFloat = 10
                    while x < size.width {
                        let rect = CGRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)
                        context.fill(Path(ellipseIn: rect), with: .color(dotColor))
                        x += step
                    }
                    y += step
                }
            }
            .ignoresSafeArea()
        }
    }
}

struct CachedLocalImage: View {
    let localPath: String?
    let remoteURL: String?
    var contentMode: ContentMode = .fill

    @State private var loadedImage: UIImage?

    var body: some View {
        Group {
            if let loadedImage {
                Image(uiImage: loadedImage)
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
        .task(id: "\(localPath ?? "")|\(remoteURL ?? "")") {
            loadLocalIfNeeded()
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

    private func loadLocalIfNeeded() {
        guard loadedImage == nil,
              let fileURL = AppGroupConfig.resolveMediaURL(relativePath: localPath),
              let data = try? Data(contentsOf: fileURL),
              let img = UIImage(data: data) else {
            return
        }
        loadedImage = img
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
