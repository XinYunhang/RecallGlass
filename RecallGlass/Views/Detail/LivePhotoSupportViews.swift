import SwiftUI
import AVFoundation
import UIKit
import ImageIO

struct BorderlessPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerContainerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

struct AnimatedImageView: UIViewRepresentable {
    let images: [UIImage]
    let duration: Double

    func makeUIView(context: Context) -> UIImageView {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFit
        iv.clipsToBounds = true
        iv.animationImages = images
        iv.animationDuration = duration
        iv.animationRepeatCount = 0
        iv.startAnimating()
        return iv
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        if uiView.animationImages?.count != images.count {
            uiView.animationImages = images
            uiView.animationDuration = duration
            uiView.startAnimating()
        }
    }
}

enum AnimatedFrameDecoder {
    nonisolated static func decodeAnimatedFrames(from fileURL: URL) -> (frames: [UIImage], duration: Double)? {
        guard let data = try? Data(contentsOf: fileURL),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return nil }

        var frames: [UIImage] = []
        var totalDuration = 0.0
        for i in 0..<min(count, 90) {
            if let cg = CGImageSourceCreateImageAtIndex(source, i, nil) {
                frames.append(UIImage(cgImage: cg))
                totalDuration += frameDelay(source: source, index: i)
            }
        }
        guard frames.count > 1 else { return nil }
        return (frames, max(totalDuration, 0.5))
    }

    nonisolated private static func frameDelay(source: CGImageSource, index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return 0.08
        }
        if let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            if let d = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, d > 0.01 { return d }
            if let d = gif[kCGImagePropertyGIFDelayTime] as? Double, d > 0.01 { return d }
        }
        if let webp = props[kCGImagePropertyWebPDictionary] as? [CFString: Any] {
            if let d = webp[kCGImagePropertyWebPUnclampedDelayTime] as? Double, d > 0.01 { return d }
            if let d = webp[kCGImagePropertyWebPDelayTime] as? Double, d > 0.01 { return d }
        }
        return 0.08
    }
}
