import SwiftUI
import UIKit
import ImageIO

struct LiquidHeaderBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                    [0.0, 0.5], [0.55, 0.45], [1.0, 0.5],
                    [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
                ],
                colors: headerPalette
            )
            .frame(height: 320)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black.opacity(0.85), location: 0.45),
                        .init(color: .black.opacity(0.25), location: 0.78),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .ignoresSafeArea(edges: .top)
        }
    }

    private var headerPalette: [Color] {
        if colorScheme == .dark {
            return [
                Color(red: 0.04, green: 0.18, blue: 0.24),
                Color(red: 0.06, green: 0.26, blue: 0.34),
                Color(red: 0.05, green: 0.17, blue: 0.28),
                Color(red: 0.05, green: 0.20, blue: 0.27),
                Color(red: 0.08, green: 0.30, blue: 0.38),
                Color(red: 0.06, green: 0.21, blue: 0.31),
                Color(red: 0.04, green: 0.10, blue: 0.15),
                Color(red: 0.05, green: 0.12, blue: 0.18),
                Color(red: 0.04, green: 0.09, blue: 0.14)
            ]
        } else {
            return [
                Color(red: 0.24, green: 0.74, blue: 0.80),
                Color(red: 0.38, green: 0.82, blue: 0.87),
                Color(red: 0.45, green: 0.81, blue: 0.93),
                Color(red: 0.42, green: 0.82, blue: 0.86),
                Color(red: 0.56, green: 0.87, blue: 0.92),
                Color(red: 0.58, green: 0.86, blue: 0.96),
                Color(red: 0.82, green: 0.94, blue: 0.97),
                Color(red: 0.86, green: 0.95, blue: 0.98),
                Color(red: 0.89, green: 0.96, blue: 0.99)
            ]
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
