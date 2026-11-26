import Foundation

/// Synthetic flute-like performances for self-tests (no microphone needed).
public enum TestSignals {
    public struct PlayedNote: Sendable { public var midi: Int; public var durationMs: Double; public var gapMs: Double
        public init(midi: Int, durationMs: Double, gapMs: Double = 25) { self.midi = midi; self.durationMs = durationMs; self.gapMs = gapMs } }

    /// Breathy flute-ish tone: strong fundamental, weak harmonics, 5 Hz vibrato, breath noise, soft attack.
    public static func render(_ notes: [PlayedNote], sampleRate: Double = 48_000, leadMs: Double = 200,
                              vibratoCents: Double = 18, noise: Double = 0.01, seed: UInt64 = 1) -> [Float] {
        var rng = seed
        func rand() -> Double { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Double(rng >> 11) / Double(1 << 53) * 2 - 1 }
        let total = leadMs + notes.reduce(0) { $0 + $1.durationMs + $1.gapMs } + 200
        var out = [Float](repeating: 0, count: Int(total / 1000 * sampleRate))
        var pos = Int(leadMs / 1000 * sampleRate)
        var phase = 0.0
        for n in notes {
            let len = Int(n.durationMs / 1000 * sampleRate)
            let f0 = Pitch.frequency(midi: Double(n.midi))
            for i in 0..<len where pos + i < out.count {
                let t = Double(i) / sampleRate
                let vib = pow(2, vibratoCents / 1200 * sin(2 * .pi * 5.2 * t))
                phase += 2 * .pi * f0 * vib / sampleRate
                let attack = min(1, t / 0.03), release = min(1, Double(len - i) / sampleRate / 0.02)
                let env = 0.3 * attack * release
                let s = sin(phase) + 0.35 * sin(2 * phase) + 0.12 * sin(3 * phase) + 0.05 * sin(4 * phase)
                out[pos + i] = Float(env * s + noise * rand() * env * 3)
            }
            pos += len + Int(n.gapMs / 1000 * sampleRate)
        }
        return out
    }
}
