import Foundation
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

    func pause() {
        player?.pause()
        isPlaying = false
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
