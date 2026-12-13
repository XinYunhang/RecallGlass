import SwiftUI
import AVFoundation
import UIKit

/// Borderless native Live Photo / dynamic photo renderer.
/// Supports auto-play, tap-to-toggle via LIVE pill, and long-press playback.
struct LivePhotoMediaView: View {
    let asset: MediaAsset
    var isActivePage: Bool = true
    var showOverlayControls: Bool = true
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
                            Text("缺失动态轨 · 点右上角菜单重新抓取媒体补全")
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
        .contentShape(Rectangle())
        .onTapGesture {
            if let onOpenLightbox {
                onOpenLightbox()
            } else if hasMotionVideo {
                togglePlayback()
            }
        }
        .onLongPressGesture(minimumDuration: 0.25) {
            if hasMotionVideo {
                userPaused = false
                startLivePlayback()
            }
        }
        .task(id: "\(asset.id)|\(asset.localVideoPath ?? "")|\(asset.remoteVideoURL ?? "")") {
            await loadAnimatedFramesIfApplicable()
            preparePlayerIfNeeded()
            if isActivePage && hasMotionVideo && !userPaused {
                startLivePlayback()
            }
        }
        .onChange(of: isActivePage) { _, active in
            if active {
                if hasMotionVideo && !userPaused {
                    startLivePlayback()
                }
            } else {
                stopLivePlayback()
            }
        }
        .onDisappear {
            releasePlayer()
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
        player?.isMuted = isMuted
        player?.play()
        isPlayingLive = true
    }

    private func stopLivePlayback() {
        player?.pause()
        isPlayingLive = false
    }

    private func releasePlayer() {
        player?.pause()
        player?.removeAllItems()
        looper = nil
        player = nil
        isPlayingLive = false
    }

    private func preparePlayerIfNeeded() {
        guard player == nil, let url = resolvedMotionURL else { return }
        let item = AVPlayerItem(url: url)
        let queue = AVQueuePlayer()
        queue.isMuted = isMuted
        queue.actionAtItemEnd = .none
        self.looper = AVPlayerLooper(player: queue, templateItem: item)
        self.player = queue
    }

    private func loadAnimatedFramesIfApplicable() async {
        guard animatedFrames.isEmpty,
              let fileURL = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath) else {
            return
        }
        let decoded = await Task.detached(priority: .userInitiated) {
            AnimatedFrameDecoder.decodeAnimatedFrames(from: fileURL)
        }.value
        if let decoded {
            animatedFrames = decoded.frames
            animatedDuration = decoded.duration
        }
    }
}
