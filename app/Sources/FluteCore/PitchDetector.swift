import Accelerate
import Foundation

/// YIN pitch detector tuned for the flute (B3 ... D7), using Accelerate for the difference function.
public final class PitchDetector {
    public struct Frame: Sendable {
        public var timeMs: Double      // centre of the analysis window (input clock)
        public var frequency: Double   // 0 if unvoiced
        public var confidence: Double  // 0...1 (1 - YIN aperiodicity)
        public var rms: Double
        public var midi: Double { frequency > 0 ? Pitch.midi(frequency: frequency) : 0 }
    }

    public let sampleRate: Double
    public let window: Int
    public let hop: Int
    public var threshold: Double = 0.15
    public var minFrequency: Double = 220     // A3: below the flute's lowest B3
    public var maxFrequency: Double = 2500    // above D7
    public var silenceRMS: Double = 0.004

    private var buffer: [Float] = []
    private var readPos = 0              // start of the next analysis window inside `buffer`
    private var consumed = 0             // samples dropped from the front of `buffer`
    private var diff: [Float]
    private let tauMin: Int, tauMax: Int
    private var span: Int { window + tauMax + 1 }

    public init(sampleRate: Double = 48_000, window: Int = 1024, hop: Int = 256) {
        self.sampleRate = sampleRate
        self.window = window
        self.hop = hop
        tauMin = max(2, Int(sampleRate / 2500))
        tauMax = Int(sampleRate / 220) + 2
        diff = [Float](repeating: 0, count: tauMax + 1)
        buffer.reserveCapacity(16_384)
    }

    public func reset() { buffer.removeAll(keepingCapacity: true); readPos = 0; consumed = 0 }

    /// Feed mono samples; returns one frame per `hop` samples once enough audio has arrived.
    public func process(_ samples: UnsafeBufferPointer<Float>) -> [Frame] {
        buffer.append(contentsOf: samples)
        var out: [Frame] = []
        while readPos + span <= buffer.count {
            out.append(analyze(at: readPos))
            readPos += hop
        }
        if readPos > 8192 {
            buffer.removeFirst(readPos)
            consumed += readPos
            readPos = 0
        }
        return out
    }

    public func process(_ samples: [Float]) -> [Frame] { samples.withUnsafeBufferPointer { process($0) } }

    private func analyze(at pos: Int) -> Frame {
        let t = (Double(consumed + pos) + Double(window) / 2) / sampleRate * 1000
        var rms: Float = 0
        buffer.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + pos, 1, &rms, vDSP_Length(window)) }
        if Double(rms) < silenceRMS { return Frame(timeMs: t, frequency: 0, confidence: 0, rms: Double(rms)) }
        // d(tau) = sum (x_j - x_{j+tau})^2 over the window
        buffer.withUnsafeBufferPointer { x in
            let base = x.baseAddress! + pos
            var e0: Float = 0
            vDSP_svesq(base, 1, &e0, vDSP_Length(window))
            for tau in 1...tauMax {
                var et: Float = 0, r: Float = 0
                vDSP_svesq(base + tau, 1, &et, vDSP_Length(window))
                vDSP_dotpr(base, 1, base + tau, 1, &r, vDSP_Length(window))
                diff[tau] = e0 + et - 2 * r
            }
        }
        // cumulative mean normalised difference
        diff[0] = 1
        var running: Float = 0
        for tau in 1...tauMax {
            running += diff[tau]
            diff[tau] = running > 0 ? diff[tau] * Float(tau) / running : 1
        }
        var tau = -1
        var t2 = tauMin
        while t2 <= tauMax {
            if Double(diff[t2]) < threshold {
                while t2 + 1 <= tauMax && diff[t2 + 1] < diff[t2] { t2 += 1 }
                tau = t2
                break
            }
            t2 += 1
        }
        if tau < 0 {
            // no dip under threshold: take global minimum but report low confidence
            var minV: Float = .greatestFiniteMagnitude
            for k in tauMin...tauMax where diff[k] < minV { minV = diff[k]; tau = k }
            if Double(minV) > 0.35 { return Frame(timeMs: t, frequency: 0, confidence: 1 - Double(minV), rms: Double(rms)) }
        }
        // parabolic interpolation
        var better = Double(tau)
        if tau > tauMin && tau < tauMax {
            let a = Double(diff[tau - 1]), b = Double(diff[tau]), c = Double(diff[tau + 1])
            let den = a - 2 * b + c
            if abs(den) > 1e-9 { better += 0.5 * (a - c) / den }
        }
        let f = sampleRate / better
        guard f >= minFrequency, f <= maxFrequency else { return Frame(timeMs: t, frequency: 0, confidence: 0, rms: Double(rms)) }
        return Frame(timeMs: t, frequency: f, confidence: 1 - Double(diff[tau]), rms: Double(rms))
    }
}
