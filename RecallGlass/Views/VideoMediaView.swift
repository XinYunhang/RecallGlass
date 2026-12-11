import SwiftUI
import AVKit
import AVFoundation
import Observation

@MainActor
@Observable
final class VideoPlaybackController {
    var player: AVPlayer?
    var isPlaying = false
    var isMuted = false
    var currentTime: Double = 0
    var duration: Double = 0
    var isScrubbing = false

    private var timeObserverToken: Any?
    private var endObserver: Any?

    func prepare(url: URL, initialDuration: Double) {
        guard player == nil else { return }
        duration = max(initialDuration, 0)
        let avItem = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: avItem)
        avPlayer.isMuted = isMuted
        self.player = avPlayer

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                if !self.isScrubbing {
                    self.currentTime = max(time.seconds, 0)
                }
                if let itemDur = avPlayer.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                    self.duration = itemDur
                }
                self.isPlaying = avPlayer.timeControlStatus == .playing || avPlayer.rate > 0
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: avItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = false
                self.player?.seek(to: .zero)
                self.currentTime = 0
            }
        }
    }

    func togglePlayPause(url: URL, initialDuration: Double) {
        if player == nil {
            prepare(url: url, initialDuration: initialDuration)
        }
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
    }

    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
    }

    func seek(to seconds: Double) {
        let upperBound = max(duration, seconds)
        let clamped = max(0, min(seconds, upperBound))
        currentTime = clamped
        player?.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
    }

    func cleanup() {
        player?.pause()
        if let token = timeObserverToken, let activePlayer = player {
            activePlayer.removeTimeObserver(token)
        }
        timeObserverToken = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player = nil
        isPlaying = false
    }
}

struct VideoMediaView: View {
    let asset: MediaAsset
    var showOverlayControls: Bool = true
    var onSaveVideo: ((MediaAsset) -> Void)? = nil
    var onOpenLightbox: (() -> Void)? = nil

    @State private var controller = VideoPlaybackController()

    private let darkMatte = Color(red: 0.067, green: 0.075, blue: 0.094)

    var body: some View {
        ZStack {
            darkMatte

            if !showOverlayControls {
                // Fullscreen Lightbox mode uses native VideoPlayer controls
                if let player = controller.player {
                    VideoPlayer(player: player)
                } else {
                    posterPlayView
                }
            } else {
                // Design C Adaptive Uncropped Video + Bottom Liquid Glass Dock
                if let player = controller.player {
                    BorderlessPlayerLayerView(player: player)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if let url = resolvedVideoURL {
                                controller.togglePlayPause(url: url, initialDuration: asset.duration ?? 0)
                            }
                        }
                } else {
                    posterPlayView
                }

                VStack {
                    Spacer()
                    bottomControlDock
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: showOverlayControls ? 18 : 0, style: .continuous))
        .onDisappear {
            controller.cleanup()
        }
    }

    private var posterPlayView: some View {
        ZStack {
            CachedLocalImage(
                localPath: asset.localImagePath,
                remoteURL: asset.remoteImageURL,
                contentMode: .fit,
                maxPixelSize: 1400
            )

            Button {
                if let url = resolvedVideoURL {
                    controller.togglePlayPause(url: url, initialDuration: asset.duration ?? 0)
                }
            } label: {
                Image(systemName: "play.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .glassEffect(.regular.tint(.black.opacity(0.4)).interactive(), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var effectiveDuration: Double {
        max(controller.duration, asset.duration ?? 0)
    }

    private var bottomControlDock: some View {
        HStack(spacing: 8) {
            Button {
                if let url = resolvedVideoURL {
                    controller.togglePlayPause(url: url, initialDuration: asset.duration ?? 0)
                }
            } label: {
                Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Text("\(formatDuration(controller.currentTime)) / \(formatDuration(effectiveDuration))")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.92))
                .monospacedDigit()

            if effectiveDuration > 0 {
                Slider(
                    value: Binding(
                        get: { controller.currentTime },
                        set: { controller.currentTime = $0 }
                    ),
                    in: 0...max(effectiveDuration, 1),
                    onEditingChanged: { editing in
                        controller.isScrubbing = editing
                        if !editing {
                            controller.seek(to: controller.currentTime)
                        }
                    }
                )
                .tint(.white)
                .controlSize(.mini)
            } else {
                Spacer(minLength: 8)
            }

            Button {
                controller.toggleMute()
            } label: {
                Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            if let onSaveVideo {
                Button {
                    onSaveVideo(asset)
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
                    controller.player?.pause()
                    controller.isPlaying = false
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
        .glassEffect(.regular.tint(.black.opacity(0.48)), in: Capsule())
    }

    private var resolvedVideoURL: URL? {
        if let local = AppGroupConfig.resolveMediaURL(relativePath: asset.localVideoPath) {
            return local
        }
        if let remote = asset.remoteVideoURL, let url = URL(string: remote) {
            return url
        }
        return nil
    }

    private func formatDuration(_ sec: Double) -> String {
        guard sec.isFinite, sec >= 0 else { return "0:00" }
        let total = Int(sec.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
