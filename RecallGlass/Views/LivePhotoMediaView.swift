import SwiftUI
import AVFoundation
import UIKit
import ImageIO

/// Borderless native Live Photo / dynamic photo renderer (no video player chrome or scrubber).
/// Auto-plays paired motion video smoothly on appear (muted), and supports native animated WebP/GIF.
struct LivePhotoMediaView: View {
    let asset: MediaAsset
    var showOverlayControls: Bool = true
    var externalPaused: Bool? = nil
    var externalMuted: Bool? = nil
    var onSaveLivePhoto: ((MediaAsset) -> Void)? = nil
    var onOpenLightbox: (() -> Void)? = nil

    @State private var isPlayingLive = false
    @State private var userPaused = false
    @State private var isMuted = true
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var animatedFrames: [UIImage] = []
    @State private var animatedDuration: Double = 1.5

    var body: some View {
        ZStack {
            Color(red: 0.067, green: 0.075, blue: 0.094)

            if !animatedFrames.isEmpty {
                AnimatedImageView(images: animatedFrames, duration: animatedDuration)
            } else {
                CachedLocalImage(
                    localPath: asset.localImagePath,
                    remoteURL: asset.remoteImageURL,
                    contentMode: .fit,
                    maxPixelSize: 1400
                )
            }

            if let player {
                BorderlessPlayerLayerView(player: player)
                    .opacity(isPlayingLive ? 1 : 0)
                    .animation(.easeInOut(duration: 0.22), value: isPlayingLive)
                    .allowsHitTesting(false)
            }

            if showOverlayControls {
                VStack {
                    Spacer()

                    if asset.isLikelyLiveMissingMotion && !hasMotionVideo && animatedFrames.isEmpty {
                        HStack {
                            Text("缺失动态轨 · 点右上角「··· → 重新提取媒体」补全")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .glassEffect(.regular.tint(.black.opacity(0.42)), in: Capsule())
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                    }

                    bottomLiveControlDock
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: showOverlayControls ? 18 : 0, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            if let onOpenLightbox {
                onOpenLightbox()
            } else if hasMotionVideo {
                togglePlayback()
            }
        }
        .task(id: "\(asset.id)|\(asset.localVideoPath ?? "")|\(asset.remoteVideoURL ?? "")") {
            syncExternalControls()
            await loadAnimatedFramesIfApplicable()
            preparePlayerIfNeeded()
            if hasMotionVideo && !effectivePaused {
                startLivePlayback()
            }
        }
        .onAppear {
            syncExternalControls()
            if hasMotionVideo && !effectivePaused {
                startLivePlayback()
            }
        }
        .onDisappear {
            player?.pause()
            isPlayingLive = false
        }
        .onChange(of: externalPaused) { _, newValue in
            guard let newValue else { return }
            userPaused = newValue
            if newValue {
                stopLivePlayback()
            } else if hasMotionVideo {
                startLivePlayback()
            }
        }
        .onChange(of: externalMuted) { _, newValue in
            guard let newValue else { return }
            isMuted = newValue
            player?.isMuted = newValue
        }
    }

    private var bottomLiveControlDock: some View {
        HStack(spacing: 10) {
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
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Spacer()

            if hasMotionVideo {
                Button {
                    isMuted.toggle()
                    player?.isMuted = isMuted
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }

            if let onSaveLivePhoto {
                Button {
                    onSaveLivePhoto(asset)
                } label: {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }

            if let onOpenLightbox {
                Button {
                    onOpenLightbox()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassEffect(.regular.tint(.black.opacity(0.45)), in: Capsule())
    }

    private var effectivePaused: Bool {
        externalPaused ?? userPaused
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

    private func syncExternalControls() {
        if let externalMuted {
            isMuted = externalMuted
            player?.isMuted = externalMuted
        }
        if let externalPaused {
            userPaused = externalPaused
        }
    }

    private func togglePlayback() {
        guard hasMotionVideo else { return }
        if isPlayingLive {
            userPaused = true
            stopLivePlayback()
        } else {
            userPaused = false
            startLivePlayback()
        }
    }

    private func startLivePlayback() {
        if player == nil {
            preparePlayerIfNeeded()
        }
        player?.isMuted = externalMuted ?? isMuted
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
        queue.isMuted = externalMuted ?? isMuted
        queue.actionAtItemEnd = .none
        let playerLooper = AVPlayerLooper(player: queue, templateItem: item)
        self.looper = playerLooper
        self.player = queue
    }

    private func loadAnimatedFramesIfApplicable() async {
        guard animatedFrames.isEmpty,
              let fileURL = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath) else {
            return
        }
        let decoded = await Task.detached(priority: .userInitiated) {
            Self.decodeAnimatedFrames(from: fileURL)
        }.value
        if let decoded {
            animatedFrames = decoded.frames
            animatedDuration = decoded.duration
        }
    }

    nonisolated private static func decodeAnimatedFrames(from fileURL: URL) -> (frames: [UIImage], duration: Double)? {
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
