import Foundation
import AVFoundation
import SwiftUI

@MainActor
final class VoiceRecorder: ObservableObject {
    @Published var recording = false
    @Published var elapsed: TimeInterval = 0

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var url: URL?

    func start() async -> Bool {
        let granted: Bool = await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { ok in
                continuation.resume(returning: ok)
            }
        }
        guard granted else { return false }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let rec = try AVAudioRecorder(url: path, settings: settings)
            rec.record()
            recorder = rec
            url = path
            elapsed = 0
            recording = true
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.elapsed = self?.recorder?.currentTime ?? 0
                }
            }
            return true
        } catch {
            return false
        }
    }

    func stop() -> (Data, Int)? {
        timer?.invalidate()
        timer = nil
        recording = false
        guard let recorder, let url else { return nil }
        let duration = Int(recorder.currentTime.rounded())
        recorder.stop()
        self.recorder = nil
        let data = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)
        self.url = nil
        guard let data, !data.isEmpty else { return nil }
        return (data, max(duration, 1))
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        recording = false
        recorder?.stop()
        recorder = nil
        if let url { try? FileManager.default.removeItem(at: url) }
        url = nil
    }
}

/// Plays a voice note from a URL, with the web's play/pause and duration.
struct VoiceBubble: View {
    let url: URL?
    let seconds: Int?
    let tint: String?

    @State private var player: AVPlayer?
    @State private var playing = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                toggle()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(HushTheme.text)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(HushColor.mix(tint, into: HushColor.base17, 0.35)))
                    .overlay(Circle().stroke(HushColor.accent(tint, alpha: 0.5), lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 2) {
                    ForEach(0..<14, id: \.self) { index in
                        Capsule()
                            .fill(HushColor.accent(tint, alpha: playing ? 0.95 : 0.55))
                            .frame(width: 2.5, height: barHeight(index))
                    }
                }
                Text(playing ? "Playing… \(seconds ?? 0)s" : "Voice note · \(seconds ?? 0)s")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(HushTheme.muted)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .onDisappear {
            player?.pause()
            playing = false
        }
    }

    private func barHeight(_ index: Int) -> CGFloat {
        let heights: [CGFloat] = [8, 14, 20, 12, 18, 24, 16, 10, 20, 14, 22, 12, 18, 9]
        return heights[index % heights.count]
    }

    private func toggle() {
        guard let url else { return }
        if player == nil {
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            player = p
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { _ in
                playing = false
                p.seek(to: .zero)
            }
        }
        if playing {
            player?.pause()
            playing = false
        } else {
            player?.play()
            playing = true
        }
    }
}
