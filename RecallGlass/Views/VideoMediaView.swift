import SwiftUI
import AVKit

struct VideoMediaView: View {
    let asset: MediaAsset
    var showOverlayControls: Bool = true
    var onSaveVideo: ((MediaAsset) -> Void)? = nil

    @State private var player: AVPlayer?
    @State private var isPlaying = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.92)
                .aspectRatio(asset.aspectRatio, contentMode: .fit)

            if let player {
                VideoPlayer(player: player)
                    .aspectRatio(asset.aspectRatio, contentMode: .fit)
            } else {
                CachedLocalImage(
                    localPath: asset.localImagePath,
                    remoteURL: asset.remoteImageURL,
                    contentMode: .fit
                )

                Button {
                    startPlaying()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 58, height: 58)
                        .glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
                }
                .buttonStyle(.plain)
            }

            if showOverlayControls, let onSaveVideo {
                VStack {
                    HStack {
                        if let duration = asset.duration, duration > 0 {
                            Text(formatDuration(duration))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .glassEffect(.regular.tint(.black.opacity(0.35)), in: Capsule())
                        }
                        Spacer()
                        Button {
                            onSaveVideo(asset)
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    Spacer()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: showOverlayControls ? 16 : 0, style: .continuous))
        .onDisappear {
            player?.pause()
        }
    }

    private func startPlaying() {
        guard let url = resolvedVideoURL else { return }
        let avPlayer = AVPlayer(url: url)
        self.player = avPlayer
        avPlayer.play()
        isPlaying = true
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
        let total = Int(sec.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
