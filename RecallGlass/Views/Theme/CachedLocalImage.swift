import SwiftUI
import UIKit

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
        let cached = (localPath?.isEmpty == false)
            ? ImageMemoryCache.shared.image(forKey: cacheKey)
            : nil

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
            .fill(AppPalette.subtleSurface)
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
