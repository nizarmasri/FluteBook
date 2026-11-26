import Foundation

/// Turns pitch frames into played-note onsets: a new note starts on a stable pitch change, or on a
/// re-articulation (tonguing) of the same pitch detected as an energy dip followed by a rise.
public final class NoteSegmenter {
    public struct Onset: Equatable, Sendable { public var timeMs: Double; public var midi: Int }

    public var stableFrames = 3          // ~16 ms at 256-sample hops / 48 kHz
    public var minConfidence = 0.8
    public var centsTolerance = 45.0
    public var dipRatio = 0.55           // energy must fall below this fraction of the running level...
    public var riseRatio = 0.8           // ...and come back above this fraction to count as a new attack

    private var candidate: Int? = nil
    private var candidateCount = 0
    private var candidateStart = 0.0
    private var current: Int? = nil
    private var level = 0.0
    private var dipped = false

    public init() {}

    public func reset() { candidate = nil; candidateCount = 0; current = nil; level = 0; dipped = false }

    public func process(_ f: PitchDetector.Frame) -> Onset? {
        let voiced = f.frequency > 0 && f.confidence >= minConfidence
        if !voiced {
            if f.rms < 0.004 { current = nil }   // real silence ends the note
            candidate = nil; candidateCount = 0
            if level > 0, f.rms < level * dipRatio { dipped = true }
            return nil
        }
        let m = f.midi
        let nearest = Int(m.rounded())
        if abs(m - Double(nearest)) * 100 > centsTolerance { return nil }
        // energy envelope for re-articulation
        var rearticulated = false
        if level > 0 && f.rms < level * dipRatio { dipped = true }
        if dipped && f.rms > level * riseRatio && nearest == current {
            rearticulated = true
            dipped = false
        }
        level = level == 0 ? f.rms : level * 0.9 + f.rms * 0.1
        if nearest == current && !rearticulated { candidate = nil; candidateCount = 0; return nil }
        if candidate == nearest { candidateCount += 1 } else { candidate = nearest; candidateCount = 1; candidateStart = f.timeMs }
        if candidateCount >= stableFrames || rearticulated {
            current = nearest
            candidate = nil; candidateCount = 0
            dipped = false
            return Onset(timeMs: rearticulated ? f.timeMs : candidateStart, midi: nearest)
        }
        return nil
    }
}
