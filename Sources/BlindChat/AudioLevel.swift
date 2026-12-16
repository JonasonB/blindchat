import AVFoundation

/// Lautstärke eines Aufnahme-Puffers als Wert von 0 (still) bis 1 (laut).
enum AudioLevel {
    static func of(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let ch = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        let rms = (sum / Float(n)).squareRoot()
        let db = 20 * log10(max(rms, 1e-7))
        // -55 dB (Raum) … -15 dB (deutliche Sprache)
        return min(1, max(0, (db + 55) / 40))
    }
}
