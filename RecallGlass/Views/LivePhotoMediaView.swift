import SwiftUI
import AVFoundation
import UIKit
import ImageIO

/// Borderless native Live Photo / dynamic photo renderer (no video player chrome or scrubber).
/// Supports paired motion video loops (tap or long-press) as well as multi-frame animated WebP/GIF.
struct LivePhotoMediaView: View {
    let asset: MediaAsset
    var onSaveLivePhoto: ((MediaAsset) -> Void)? = nil
    var onOpenLightbox: (() -> Void)? = nil

    @State private var isPlayingLive = false
    @State private var isMuted = true
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var animatedFrames: [UIImage] = []
    @State private var animatedDuration: Double = 1.5

    var body: some View {
        ZStack {
            // Base crisp static photo (or animated WebP/GIF when multi-frame)
            if !animatedFrames.isEmpty {
                AnimatedImageView(images: animatedFrames, duration: animatedDuration)
                    .aspectRatio(asset.aspectRatio, contentMode: .fit)
            } else {
                CachedLocalImage(
                    localPath: asset.localImagePath,
                    remoteURL: asset.remoteImageURL,
                    contentMode: .fit
                )
            }

            // Borderless motion layer that smoothly cross-fades over the still image
            if let player {
                BorderlessPlayerLayerView(player: player)
                    .opacity(isPlayingLive ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: isPlayingLive)
                    .allowsHitTesting(false)
            }

            // Top-left LIVE glass badge + Top-right quick controls
            VStack {
                HStack {
                    Button {
                        togglePlayback()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isPlayingLive ? "livephoto.play" : "livephoto")
                                .font(.system(size: 12, weight: .semibold))
                                .symbolEffect(.pulse, isActive: isPlayingLive)
                            Text("LIVE")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    HStack(spacing: 6) {
                        if hasMotionVideo && isPlayingLive {
                            Button {
                                isMuted.toggle()
                                player?.isMuted = isMuted
                            } label: {
                                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
                            }
                            .buttonStyle(.plain)
                        }

                        if let onSaveLivePhoto {
                            Button {
                                onSaveLivePhoto(asset)
                            } label: {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(10)

                Spacer()

                if asset.isLikelyLiveMissingMotion && !hasMotionVideo && animatedFrames.isEmpty {
                    HStack {
                        Text("已保存高清静图 · 点右上角抖音授权可补全实况动态轨")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .glassEffect(.regular.tint(.black.opacity(0.35)), in: Capsule())
                        Spacer()
                    }
                    .padding(10)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            if hasMotionVideo {
                togglePlayback()
            } else {
                onOpenLightbox?()
            }
        }
        .onLongPressGesture(minimumDuration: 0.25, pressing: { pressing in
            guard hasMotionVideo else { return }
            if pressing {
                startLivePlayback()
            } else {
                stopLivePlayback()
            }
        }, perform: {})
        .task(id: asset.id) {
            loadAnimatedFramesIfApplicable()
            preparePlayerIfNeeded()
        }
        .onDisappear {
            player?.pause()
        }
    }

    private var hasMotionVideo: Bool {
        resolvedMotionURL != nil
    }

    private var resolvedMotionURL: URL? {
        if let local = AppGroupConfig.resolveMediaURL(relativePath: asset.localVideoPath) {
            return local
        }
        if let remote = asset.remoteVideoURL, let url = URL(string: remote) {
            return url
        }
        return nil
    }

    private func togglePlayback() {
        guard hasMotionVideo else { return }
        if isPlayingLive {
            stopLivePlayback()
        } else {
            startLivePlayback()
        }
    }

    private func startLivePlayback() {
        if player == nil {
            preparePlayerIfNeeded()
        }
        player?.isMuted = isMuted
        player?.seek(to: .zero)
        player?.play()
        isPlayingLive = true
    }

    private func stopLivePlayback() {
        player?.pause()
        isPlayingLive = false
    }

    private func preparePlayerIfNeeded() {
        guard player == nil, let url = resolvedMotionURL else { return }
        let item = AVPlayerItem(url: url)
        let queue = AVQueuePlayer()
        queue.isMuted = isMuted
        queue.actionAtItemEnd = .none
        let playerLooper = AVPlayerLooper(player: queue, templateItem: item)
        self.looper = playerLooper
        self.player = queue
    }

    private func loadAnimatedFramesIfApplicable() {
        guard animatedFrames.isEmpty,
              let fileURL = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath),
              let data = try? Data(contentsOf: fileURL),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return }

        var frames: [UIImage] = []
        var totalDuration = 0.0
        for i in 0..<min(count, 90) {
            if let cg = CGImageSourceCreateImageAtIndex(source, i, nil) {
                frames.append(UIImage(cgImage: cg))
                totalDuration += frameDelay(source: source, index: i)
            }
        }
        if frames.count > 1 {
            animatedFrames = frames
            animatedDuration = max(totalDuration, 0.5)
        }
    }

    private func frameDelay(source: CGImageSource, index: Int) -> Double {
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

struct BorderlessPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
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
