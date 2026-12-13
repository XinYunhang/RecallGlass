import SwiftUI
import AVKit

struct VideoMediaView: View {
    let asset: MediaAsset
    var isActivePage: Bool = true
    var showOverlayControls: Bool = true
    var onSaveVideo: ((MediaAsset) -> Void)? = nil
    var onOpenLightbox: (() -> Void)? = nil

    @State private var controller = VideoPlaybackController()

    private let darkMatte = Color(red: 0.067, green: 0.075, blue: 0.094)

    var body: some View {
        ZStack {
            darkMatte

            if !showOverlayControls {
                if let player = controller.player {
                    VideoPlayer(player: player)
                } else {
                    posterPlayView
                }
            } else {
                if let player = controller.player {
                    BorderlessPlayerLayerView(player: player)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            togglePlay()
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
        .onChange(of: isActivePage) { _, active in
            if !active {
                controller.pause()
            }
        }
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
                togglePlay()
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
                togglePlay()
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
                    controller.pause()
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

    private func togglePlay() {
        guard let url = resolvedVideoURL else { return }
        controller.togglePlayPause(url: url, initialDuration: asset.duration ?? 0)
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
