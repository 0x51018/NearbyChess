import AVFoundation
import UIKit

/// Move sounds and haptics.
/// Sounds are lichess's "standard" set (AGPLv3+, recorded wooden pieces), bundled as CAF files;
/// a synthesised fallback is used only if a file is missing. Sounds follow the silent switch
/// (ambient session) and both sound and vibration can be turned off in Settings.
@MainActor
final class Feedback {
    static let shared = Feedback()

    static let soundKey = "soundOn"
    static let hapticsKey = "hapticsOn"

    enum Sound: CaseIterable { case move, capture, notify }
    enum Ending { case win, loss, draw }

    private static let files: [Sound: String] = [.move: "Move", .capture: "Capture", .notify: "GenericNotify"]

    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Sound: AVAudioPCMBuffer] = [:]
    private var prepared = false

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let notification = UINotificationFeedbackGenerator()

    private var soundOn: Bool { UserDefaults.standard.object(forKey: Self.soundKey) as? Bool ?? true }
    private var hapticsOn: Bool { UserDefaults.standard.object(forKey: Self.hapticsKey) as? Bool ?? true }

    func prepare() {
        guard !prepared else { return }
        prepared = true
        lightImpact.prepare()
        mediumImpact.prepare()
        notification.prepare()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        // Small hardware buffer: the default adds tens of milliseconds before a sound is heard.
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)
        for sound in Sound.allCases { buffers[sound] = (load(sound) ?? synthesize(sound)).trimmingLeadingSilence() }
        if ProcessInfo.processInfo.arguments.contains("-soundcheck") {
            for sound in Sound.allCases {
                let ms = Double(buffers[sound]?.frameLength ?? 0) / format.sampleRate * 1000
                NSLog("SOUNDCHECK %@ %.1f ms (file: %@)", "\(sound)", ms, load(sound) == nil ? "missing" : "ok")
            }
        }
        for _ in 0..<4 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.startEngine() }
        }
        startEngine()
    }

    /// (Re)starts the engine and keeps every player node running, so scheduling a buffer plays immediately
    /// instead of waiting for a node or the engine to spin up at the moment of the move.
    func startEngine() {
        guard prepared else { return }
        if !engine.isRunning { try? engine.start() }
        guard engine.isRunning else { return }
        for player in players where !player.isPlaying { player.play() }
    }

    /// Sound + haptic for a move, chosen from its SAN.
    func moved(san: String) {
        let isCapture = san.contains("x")
        play(isCapture ? .capture : .move)
        guard hapticsOn else { return }
        if san.contains("+") || san.contains("#") {
            notification.notificationOccurred(.warning)
            notification.prepare()
        } else if isCapture || san.hasPrefix("O-O") {
            mediumImpact.impactOccurred()
            mediumImpact.prepare()
        } else {
            lightImpact.impactOccurred()
            lightImpact.prepare()
        }
    }

    /// Physical-clock style press.
    func clockPressed() {
        guard hapticsOn else { return }
        mediumImpact.impactOccurred(intensity: 0.8)
        mediumImpact.prepare()
    }

    func gameStarted() {
        play(.notify)
    }

    func gameEnded(_ ending: Ending) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.play(.notify)
            guard self.hapticsOn else { return }
            switch ending {
            case .win, .draw: self.notification.notificationOccurred(.success)
            case .loss: self.notification.notificationOccurred(.error)
            }
        }
    }

    /// Light click for browsing moves.
    func step(san: String?) {
        guard let san else { return }
        play(san.contains("x") ? .capture : .move)
    }

    private func play(_ sound: Sound) {
        guard soundOn else { return }
        if !prepared { prepare() }
        if !engine.isRunning { startEngine() }
        guard let buffer = buffers[sound], !players.isEmpty else { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    // MARK: Loading

    /// Reads a bundled sound and converts it to the engine format if needed.
    private func load(_ sound: Sound) -> AVAudioPCMBuffer? {
        guard let name = Self.files[sound],
              let url = Bundle.main.url(forResource: name, withExtension: "caf"),
              let file = try? AVAudioFile(forReading: url),
              let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: source)) != nil else { return nil }
        if source.format == format { return source }
        guard let converter = AVAudioConverter(from: source.format, to: format) else { return nil }
        let ratio = format.sampleRate / source.format.sampleRate
        guard let output = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(Double(source.frameLength) * ratio) + 1024)
        else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return source
        }
        return error == nil ? output : nil
    }

    // MARK: Synthesised fallback

    private func synthesize(_ sound: Sound) -> AVAudioPCMBuffer {
        switch sound {
        case .move:
            return render(0.12) { t in Self.knock(t, freq: 540, decay: 55, noise: 0.28) * 0.55 }
        case .capture:
            return render(0.17) { t in
                (Self.knock(t, freq: 310, decay: 32, noise: 0.5) + Self.knock(t, freq: 620, decay: 60, noise: 0) * 0.4) * 0.6
            }
        case .notify:
            return render(0.8) { t in
                let notes = [523.25, 659.25, 783.99]
                return notes.enumerated().reduce(0.0) { sum, item in
                    let start = Double(item.offset) * 0.06
                    guard t >= start else { return sum }
                    return sum + sin(2 * .pi * item.element * (t - start)) * Self.envelope(t - start, attack: 0.01, decay: 3.5)
                } * 0.16
            }
        }
    }

    private func render(_ duration: Double, _ sample: (Double) -> Double) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(duration * format.sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let data = buffer.floatChannelData![0]
        for i in 0..<Int(frames) {
            data[i] = Float(max(-1, min(1, sample(Double(i) / format.sampleRate))))
        }
        return buffer
    }

    private static func envelope(_ t: Double, attack: Double, decay: Double) -> Double {
        guard t >= 0 else { return 0 }
        return min(1, t / attack) * exp(-t * decay)
    }

    /// Short wooden "tock": a decaying tone plus a burst of deterministic noise.
    private static func knock(_ t: Double, freq: Double, decay: Double, noise: Double) -> Double {
        guard t >= 0 else { return 0 }
        let tone = sin(2 * .pi * freq * t) + 0.35 * sin(2 * .pi * freq * 2.4 * t)
        let hash = sin(t * 91_337.0) * 43_758.5453
        let grain = (hash - hash.rounded(.down)) * 2 - 1
        return tone * envelope(t, attack: 0.002, decay: decay) + grain * noise * envelope(t, attack: 0.001, decay: decay * 6)
    }
}

private extension AVAudioPCMBuffer {
    /// Drops silence before the first audible sample (MP3-sourced files carry ~60 ms of it), keeping 1 ms.
    func trimmingLeadingSilence(threshold: Float = 0.004) -> AVAudioPCMBuffer {
        guard let samples = floatChannelData?[0], frameLength > 0 else { return self }
        let count = Int(frameLength)
        var first = 0
        while first < count && abs(samples[first]) < threshold { first += 1 }
        let start = max(0, first - Int(format.sampleRate / 1000))
        guard start > 0, start < count,
              let trimmed = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count - start))
        else { return self }
        trimmed.frameLength = AVAudioFrameCount(count - start)
        for channel in 0..<Int(format.channelCount) {
            guard let source = floatChannelData?[channel], let target = trimmed.floatChannelData?[channel] else { continue }
            target.update(from: source + start, count: count - start)
        }
        return trimmed
    }
}
