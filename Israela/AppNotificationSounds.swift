import AVFoundation
import UserNotifications

enum AppNotificationSounds {
    static let fileName = "sos_double_beep.caf"

    static var bundled: UNNotificationSound {
        guard Bundle.main.url(forResource: "sos_double_beep", withExtension: "caf") != nil else {
            return .default
        }
        return UNNotificationSound(named: UNNotificationSoundName(rawValue: fileName))
    }
}

@MainActor
final class AppNotificationSoundPlayer {
    static let shared = AppNotificationSoundPlayer()

    private var player: AVAudioPlayer?

    func playInAppAlert(repeatCount: Int = 2, volume: Float = 1.0) {
        guard let url = Bundle.main.url(forResource: "sos_double_beep", withExtension: "caf") else {
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer.volume = volume
            audioPlayer.prepareToPlay()
            player = audioPlayer
            scheduleNextPlay(on: audioPlayer, playsLeft: repeatCount, pauseBetween: 0.18)
        } catch {
            return
        }
    }

    private func scheduleNextPlay(on audioPlayer: AVAudioPlayer, playsLeft: Int, pauseBetween: TimeInterval) {
        guard playsLeft > 0 else { return }

        audioPlayer.currentTime = 0
        audioPlayer.play()

        DispatchQueue.main.asyncAfter(deadline: .now() + audioPlayer.duration + pauseBetween) { [weak self] in
            self?.scheduleNextPlay(on: audioPlayer, playsLeft: playsLeft - 1, pauseBetween: pauseBetween)
        }
    }
}
