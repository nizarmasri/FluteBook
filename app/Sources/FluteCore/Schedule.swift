import Foundation

/// Converts score time to wall-clock time for a given tempo factor, with lead-in.
public struct PlaybackClock: Sendable {
    public var tempoFactor: Double      // 1.0 = score tempo, 0.5 = half speed
    public var leadInMs: Double         // count-in before score time 0
    public init(tempoFactor: Double = 1, leadInMs: Double = 0) { self.tempoFactor = tempoFactor; self.leadInMs = leadInMs }
    public func wall(fromScore ms: Double) -> Double { leadInMs + ms / max(0.05, tempoFactor) }
    public func score(fromWall ms: Double) -> Double { (ms - leadInMs) * max(0.05, tempoFactor) }
}

/// Index of the note sounding (or most recently started) at a score time. Binary search over onsets.
public func noteIndex(at scoreMs: Double, in notes: [ScoreNote]) -> Int? {
    guard !notes.isEmpty, scoreMs >= notes[0].onMs else { return nil }
    var lo = 0, hi = notes.count - 1
    while lo < hi {
        let mid = (lo + hi + 1) / 2
        if notes[mid].onMs <= scoreMs { lo = mid } else { hi = mid - 1 }
    }
    return lo
}

/// Transposition helpers for the "Fit to flute" control.
public enum RangeFit {
    /// Octave shift (in octaves) that keeps the most notes inside the flute range, preferring the sweet range.
    public static func bestOctaveShift(_ pitches: [Int]) -> Int {
        guard !pitches.isEmpty else { return 0 }
        var best = 0
        var bestKey = (Int.max, Int.max, Int.max)
        for k in -3...3 {
            let sh = pitches.map { $0 + 12 * k }
            let out = sh.filter { !Pitch.fluteRange.contains($0) }.count
            let unsweet = sh.filter { !Pitch.fluteSweetRange.contains($0) }.count
            let key = (out, unsweet, abs(k))
            if key < bestKey { bestKey = key; best = k }
        }
        return best
    }
    public static func outOfRange(_ pitches: [Int], shift: Int) -> Int {
        pitches.filter { !Pitch.fluteRange.contains($0 + shift) }.count
    }
}
