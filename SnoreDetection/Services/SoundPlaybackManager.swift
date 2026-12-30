import AVFoundation
import Foundation

@MainActor
final class SoundPlaybackManager: ObservableObject {
    @Published private(set) var currentSoundID: String?
    @Published private(set) var isPlaying = false

    private var player: AVQueuePlayer?
    private var playerLooper: AVPlayerLooper?
    private var playbackDiagnosticsTask: Task<Void, Never>?

    func togglePlayback(for sound: SleepSound) {
        if currentSoundID == sound.id {
            if isPlaying {
                pause()
            } else {
                player?.play()
                isPlaying = true
            }
            return
        }

        guard let url = sound.resolvedAudioURL else {
            print("❌ URL d'àudio invàlida per al so \(sound.id)")
            return
        }

        print("🔊 URL d'àudio: \(url.absoluteString)")
        stop()

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.allowBluetoothHFP, .mixWithOthers]
            )
            try audioSession.setActive(true)
        } catch {
            print("❌ No s'ha pogut activar l'àudio per reproduir: \(error.localizedDescription)")
            return
        }

        let item = AVPlayerItem(url: url)
        let queuePlayer = AVQueuePlayer()
        let looper = AVPlayerLooper(
            player: queuePlayer,
            templateItem: item
        )

        player = queuePlayer
        playerLooper = looper
        currentSoundID = sound.id

        queuePlayer.play()
        isPlaying = true
        print("▶️ Reproduint en bucle: \(sound.localizedTitle)")

        playbackDiagnosticsTask = Task { [weak self, weak item] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)

            guard !Task.isCancelled else { return }

            if let error = item?.error {
                print("❌ Error AVPlayer: \(error.localizedDescription)")
                await MainActor.run {
                    self?.isPlaying = false
                }
            } else if item?.status == .failed {
                print("❌ AVPlayer ha fallat reproduint: \(url.absoluteString)")
                await MainActor.run {
                    self?.isPlaying = false
                }
            }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func stop() {
        playbackDiagnosticsTask?.cancel()
        playbackDiagnosticsTask = nil

        player?.pause()
        player?.removeAllItems()
        playerLooper?.disableLooping()

        playerLooper = nil
        player = nil
        currentSoundID = nil
        isPlaying = false
    }

    func isPlaying(_ sound: SleepSound) -> Bool {
        currentSoundID == sound.id && isPlaying
    }
}
