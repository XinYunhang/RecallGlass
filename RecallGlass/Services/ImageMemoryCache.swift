import Foundation
import UIKit
import ImageIO

final class ImageMemoryCache: @unchecked Sendable {
    static let shared = ImageMemoryCache()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 140
        c.totalCostLimit = 90 * 1024 * 1024
        return c
    }()

    private init() {}

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ image: UIImage, forKey key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: max(cost, 1))
    }

    func removeAll() {
        cache.removeAllObjects()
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
