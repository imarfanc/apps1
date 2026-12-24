import AppKit

/// The chime a shot plays when Settings › Screenshots says to: two soft bell
/// notes built here from sine waves, so there is no sound file to ship. It is
/// made once, kept in memory as a WAV, and played with NSSound. Copy, Save and
/// Discard (on the card and in the editor) have their own short sounds, made
/// the same way (`Kind`).
enum ScreenshotSound {
    // ─── Tuning: what the chime sounds like ────────────────────────────────────
    //
    // The two notes, in hertz, and when each starts, in seconds. A5 then E6, a
    // fifth apart and rising: bright without being sharp.
    static let notes: [(hertz: Double, start: Double)] = [(880, 0), (1318.51, 0.07)]
    // How long the whole chime lasts, in seconds.
    static let length = 0.6
    // How fast each note fades: the seconds it takes to drop to about a third.
    // Smaller is crisper, larger rings longer.
    static let fade = 0.16
    // How loud, from 0 (silent) to 1 (as loud as macOS's own volume allows).
    static let volume: Float = 0.4

    // The editor's Copy tick: one high note that fades fast, softer than the
    // chime, so it says "done" without drawing attention.
    static let copyNotes: [(hertz: Double, start: Double)] = [(1567.98, 0)]
    static let copyLength = 0.16
    static let copyFade = 0.035
    static let copyVolume: Float = 0.22
    // Save: two quick notes going up, warmer and lower than the chime: "kept".
    static let saveNotes: [(hertz: Double, start: Double)] = [(659.25, 0), (987.77, 0.06)]
    static let saveLength = 0.32
    static let saveFade = 0.08
    static let saveVolume: Float = 0.28
    // Discard: the same shape going down, a little softer: "gone".
    static let discardNotes: [(hertz: Double, start: Double)] = [(587.33, 0), (392.0, 0.06)]
    static let discardLength = 0.32
    static let discardFade = 0.08
    static let discardVolume: Float = 0.26

    /// The four sounds, each with its own switch in Settings › Screenshots › Sounds.
    enum Kind: String, CaseIterable {
        case shot, copy, save, discard
    }

    static let sampleRate = 44_100.0
    @MainActor private static var sounds: [Kind: NSSound] = [:]

    /// Plays one of the sounds, starting it again if it is still ringing.
    @MainActor
    static func play(_ kind: Kind = .shot) {
        if sounds[kind] == nil { sounds[kind] = NSSound(data: wav(samples(kind))) }
        guard let sound = sounds[kind] else { return }
        sound.stop()
        sound.volume = volume(kind)
        sound.play()
    }

    static func volume(_ kind: Kind) -> Float {
        switch kind {
        case .shot: volume
        case .copy: copyVolume
        case .save: saveVolume
        case .discard: discardVolume
        }
    }

    static func samples(_ kind: Kind) -> [Float] {
        switch kind {
        case .shot: samples()
        case .copy: copySamples()
        case .save: samples(notes: saveNotes, length: saveLength, fade: saveFade)
        case .discard: samples(notes: discardNotes, length: discardLength, fade: discardFade)
        }
    }

    /// The Copy tick as samples, built like the chime.
    static func copySamples() -> [Float] { samples(notes: copyNotes, length: copyLength, fade: copyFade) }

    /// The chime as samples from -1 to 1. Each note is a bell: its own pitch,
    /// and quieter overtones an octave and a twelfth above that fade faster.
    static func samples() -> [Float] { samples(notes: notes, length: length, fade: fade) }

    static func samples(notes: [(hertz: Double, start: Double)], length: Double, fade: Double) -> [Float] {
        let count = Int(length * sampleRate)
        var output = [Float](repeating: 0, count: count)
        for note in notes {
            let first = Int(note.start * sampleRate)
            for index in first..<count {
                let time = Double(index - first) / sampleRate
                // A 4 ms rise, so a note never starts with a click.
                let rise = min(1, time / 0.004)
                let tone = sin(2 * .pi * note.hertz * time) * exp(-time / fade)
                    + 0.3 * sin(2 * .pi * note.hertz * 2 * time) * exp(-time / (fade / 2))
                    + 0.08 * sin(2 * .pi * note.hertz * 3 * time) * exp(-time / (fade / 3))
                output[index] += Float(rise * tone)
            }
        }
        // The last 30 ms fade to nothing, so it never clicks off.
        let tail = Int(0.03 * sampleRate)
        for index in max(0, count - tail)..<count { output[index] *= Float(count - index) / Float(tail) }
        let peak = output.map(abs).max() ?? 0
        return peak > 0 ? output.map { $0 / peak * 0.8 } : output
    }

    /// The samples as a 16-bit mono WAV file, which NSSound plays from memory.
    static func wav(_ input: [Float]? = nil) -> Data {
        let pcm = (input ?? samples()).map { Int16(max(-1, min(1, $0)) * Float(Int16.max)) }
        let bytes = pcm.count * MemoryLayout<Int16>.size
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func append(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
        append("RIFF"); append(UInt32(36 + bytes)); append("WAVE")
        append("fmt "); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate) * 2); append(UInt16(2)); append(UInt16(16))
        append("data"); append(UInt32(bytes))
        for sample in pcm { append(sample) }
        return data
    }
}
