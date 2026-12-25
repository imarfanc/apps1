import AVFoundation

/// Which click a key makes. Bigger keys sound lower.
enum KeySoundKind: CaseIterable {
    case key, modifier, space, delete

    static func kind(for key: LayoutKey) -> KeySoundKind {
        if key.modifier != nil { return .modifier }
        switch key.code {
        case 49, 36, 76: return .space
        case 51, 117: return .delete
        default: return .key
        }
    }
}

/// Plays a short click for each key press. The clicks are synthesised here;
/// `samples(for:)` is the one place to swap in recorded sounds later.
final class KeySound {
    var isEnabled = true
    /// 0 to 1.
    var volume: Float = 0.7 { didSet { engine.mainMixerNode.outputVolume = volume } }

    private static let sampleRate = 44_100.0
    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: KeySound.sampleRate, channels: 2)
    /// A few players, so quick taps overlap instead of cutting each other off.
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [KeySoundKind: [AVAudioPCMBuffer]] = [:]
    private var plays = 0
    private var idleTimer: Timer?

    func play(_ kind: KeySoundKind) {
        guard isEnabled, start(), let variants = buffers[kind], !variants.isEmpty else { return }
        // Cycling through slightly different pitches keeps fast typing from sounding like a machine.
        plays += 1
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(variants[plays % variants.count], at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
        // Let go of the audio device once typing stops.
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in self?.engine.pause() }
    }

    private func start() -> Bool {
        guard let format else { return false }
        if players.isEmpty {
            for _ in 0..<4 {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                players.append(player)
            }
            engine.mainMixerNode.outputVolume = volume
            for kind in KeySoundKind.allCases {
                buffers[kind] = [0.96, 1, 1.05].compactMap { Self.buffer(Self.samples(for: kind, pitch: $0), format: format) }
            }
        }
        if !engine.isRunning {
            do { try engine.start() } catch { return false }
        }
        return true
    }

    private static func buffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for channel in 0..<Int(format.channelCount) {
            for (index, sample) in samples.enumerated() { channels[channel][index] = sample }
        }
        return buffer
    }

    /// One click: a sharp tick of noise, a short ringing tone, and a low thump under it.
    static func samples(for kind: KeySoundKind, pitch: Double = 1) -> [Float] {
        let tone: Double, thump: Double, ring: Double, gain: Double
        switch kind {
        case .key: (tone, thump, ring, gain) = (1700, 210, 0.006, 0.5)
        case .modifier: (tone, thump, ring, gain) = (1250, 170, 0.008, 0.45)
        case .delete: (tone, thump, ring, gain) = (1450, 190, 0.007, 0.5)
        case .space: (tone, thump, ring, gain) = (950, 130, 0.012, 0.55)
        }
        let count = Int(sampleRate * 0.07)
        // The same noise every time, so the sound is identical on every run.
        var seed: UInt32 = 0x2F6E_2B1D
        return (0..<count).map { index in
            let time = Double(index) / sampleRate
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Double(seed >> 8) / Double(1 << 23) - 1
            let tick = noise * exp(-time / 0.0012) * 0.5
            let body = sin(2 * .pi * tone * pitch * time) * exp(-time / ring) * 0.55
            let low = sin(2 * .pi * thump * pitch * time) * exp(-time / 0.016) * 0.6
            // Fade the last few milliseconds so the click ends without a pop.
            let tail = min(1, Double(count - index) / (sampleRate * 0.004))
            return Float((tick + body + low) * gain * tail)
        }
    }
}
