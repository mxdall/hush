import Foundation
import AVFoundation

/// Keeps the process alive in the background by holding an audio session with a
/// silent loop. This is what lets the realtime socket keep receiving while Hush
/// is not on screen. It needs no Apple entitlement (background modes are
/// available to a free account), and it costs battery.
@MainActor
final class BackgroundKeeper {
    static let shared = BackgroundKeeper()

    private var player: AVAudioPlayer?

    var isRunning: Bool { player != nil }

    func start() {
        if player != nil { return }
        guard !Session.demoMode else { return }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            return
        }

        guard let data = BackgroundKeeper.silentWav(seconds: 2) else { return }
        do {
            let audio = try AVAudioPlayer(data: data)
            audio.numberOfLoops = -1
            audio.prepareToPlay()
            audio.play()
            player = audio
        } catch {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// A two second mono 8 kHz silent WAV, built in code so no audio asset ships.
    private static func silentWav(seconds: Int) -> Data? {
        let sampleRate = 8000
        let channels = 1
        let bits = 16
        let frames = sampleRate * seconds
        let dataSize = frames * channels * bits / 8

        var out = Data()
        func ascii(_ text: String) {
            out.append(contentsOf: Array(text.utf8))
        }
        func u32(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { out.append(contentsOf: $0) }
        }
        func u16(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { out.append(contentsOf: $0) }
        }

        ascii("RIFF")
        u32(UInt32(36 + dataSize))
        ascii("WAVE")
        ascii("fmt ")
        u32(16)
        u16(1)
        u16(UInt16(channels))
        u32(UInt32(sampleRate))
        u32(UInt32(sampleRate * channels * bits / 8))
        u16(UInt16(channels * bits / 8))
        u16(UInt16(bits))
        ascii("data")
        u32(UInt32(dataSize))
        out.append(Data(count: dataSize))
        return out
    }
}
