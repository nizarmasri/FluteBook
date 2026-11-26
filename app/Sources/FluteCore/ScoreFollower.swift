import Foundation

/// Online note-level score follower for a monophonic instrument.
///
/// Matches detected onsets against the expected notes ahead of the cursor (tolerating wrong, extra and skipped
/// notes), keeps a tempo estimate to glide the cursor between notes, and re-synchronises globally after a run
/// of unmatched notes (e.g. the player jumped to another bar).
public final class ScoreFollower {
    public struct State: Equatable, Sendable {
        public var index: Int?            // last confirmed note
        public var tempoRatio: Double     // performance speed / score speed
        public var lost: Bool
    }

    public let notes: [ScoreNote]
    public var lookahead = 6
    public var resyncAfter = 4
    public private(set) var state: State
    private var lastMatchWallMs: Double = 0
    private var misses = 0
    private var recent: [Int] = []       // recent detected pitches (for re-sync)

    public init(notes: [ScoreNote], startIndex: Int? = nil) {
        self.notes = notes
        state = State(index: startIndex, tempoRatio: 1, lost: false)
    }

    public func jump(to index: Int, wallMs: Double) {
        state.index = index; state.lost = false; misses = 0; lastMatchWallMs = wallMs; recent.removeAll()
    }

    /// Feed a detected onset (wall clock ms). Returns the updated state.
    @discardableResult
    public func onset(midi: Int, wallMs: Double) -> State {
        recent.append(midi)
        if recent.count > 8 { recent.removeFirst(recent.count - 8) }
        let from = (state.index ?? -1) + 1
        var match: Int? = nil
        var bestCost = Double.infinity
        let upper = min(notes.count - 1, from + lookahead - 1)
        if from <= upper {
            for j in from...upper {
                let p = notes[j].midi
                let cost: Double
                if p == midi { cost = Double(j - from) }               // skipped notes cost 1 each
                else if abs(p - midi) == 12 { cost = Double(j - from) + 1.5 }   // octave slip
                else { continue }
                if cost < bestCost { bestCost = cost; match = j }
            }
        }
        // Also accept a re-articulation of the current note (repeated-note detection jitter): no move.
        if match == nil, let i = state.index, notes[i].midi == midi, wallMs - lastMatchWallMs < 120 {
            return state
        }
        if let j = match, bestCost <= 3.5 {
            if let i = state.index, j > i {
                let scoreDelta = notes[j].onMs - notes[i].onMs
                let wallDelta = wallMs - lastMatchWallMs
                if scoreDelta > 30, wallDelta > 30 {
                    let r = scoreDelta / wallDelta
                    if r > 0.25 && r < 4 { state.tempoRatio = state.tempoRatio * 0.7 + r * 0.3 }
                }
            }
            state.index = j
            state.lost = false
            lastMatchWallMs = wallMs
            misses = 0
            return state
        }
        misses += 1
        if misses >= resyncAfter, let j = resync() {
            state.index = j; state.lost = false; misses = 0; lastMatchWallMs = wallMs
        } else if misses >= resyncAfter {
            state.lost = true
        }
        return state
    }

    /// Find the unique best position for the recent pitch pattern anywhere in the score.
    private func resync() -> Int? {
        let pat = Array(recent.suffix(5))
        guard pat.count >= 4 else { return nil }
        var best: (score: Int, end: Int)? = nil
        var ties = 0
        let n = notes.count
        guard n >= pat.count else { return nil }
        for start in 0...(n - pat.count) {
            var s = 0
            for k in 0..<pat.count where notes[start + k].midi == pat[k] { s += 1 }
            if best == nil || s > best!.score { best = (s, start + pat.count - 1); ties = 0 }
            else if s == best!.score { ties += 1 }
        }
        guard let b = best, b.score >= pat.count - 1, ties == 0 else { return nil }
        return b.end
    }

    /// Smooth cursor position in score ms: glide from the last confirmed note at the estimated tempo, but never
    /// past the onset of the next expected note (the cursor waits for the player).
    public func cursorScoreMs(wallMs: Double) -> Double? {
        guard let i = state.index else { return nil }
        let base = notes[i].onMs
        let glide = base + max(0, wallMs - lastMatchWallMs) * state.tempoRatio
        let cap = i + 1 < notes.count ? notes[i + 1].onMs - 1 : notes[i].offMs
        return min(glide, cap)
    }
}
