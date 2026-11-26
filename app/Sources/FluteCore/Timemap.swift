import Foundation

/// One played note in performance order (repeats expanded), with times in milliseconds at score tempo.
public struct ScoreNote: Equatable, Sendable {
    public var id: String
    public var midi: Int
    public var onMs: Double
    public var offMs: Double
    public var index: Int
    public init(id: String, midi: Int, onMs: Double, offMs: Double, index: Int) {
        self.id = id; self.midi = midi; self.onMs = onMs; self.offMs = offMs; self.index = index
    }
}

/// Parsed Verovio timemap (`renderToTimemap`).
public struct Timemap: Sendable {
    public struct Event: Sendable { public var ms: Double; public var qstamp: Double; public var on: [String]; public var off: [String]; public var tempo: Double?; public var measureOn: String? }
    public var events: [Event]
    /// Tempo (quarter notes per minute) Verovio used for `ms` values at the start.
    public var baseTempo: Double
    public var durationMs: Double { events.last?.ms ?? 0 }

    public init(json: String) throws {
        guard let data = json.data(using: .utf8),
              let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw NSError(domain: "Timemap", code: 1, userInfo: [NSLocalizedDescriptionKey: "bad timemap JSON"])
        }
        var evs: [Event] = []
        var tempo: Double? = nil
        for e in arr {
            let ms = (e["tstamp"] as? NSNumber)?.doubleValue ?? 0
            let q = (e["qstamp"] as? NSNumber)?.doubleValue ?? 0
            let t = (e["tempo"] as? NSNumber)?.doubleValue
            if tempo == nil, let t { tempo = t }
            evs.append(Event(ms: ms, qstamp: q, on: e["on"] as? [String] ?? [], off: e["off"] as? [String] ?? [],
                             tempo: t, measureOn: e["measureOn"] as? String))
        }
        events = evs
        baseTempo = tempo ?? 120
    }

    /// Build the performance-order note list. `pitchOf` maps a note id to its MIDI pitch (from Verovio).
    public func notes(pitchOf: (String) -> Int?) -> [ScoreNote] {
        var open: [String: (Double, Int)] = [:]   // id -> (onMs, index in out)
        var out: [ScoreNote] = []
        for e in events {
            for id in e.off {
                if let (_, idx) = open.removeValue(forKey: id) { out[idx].offMs = e.ms }
            }
            for id in e.on {
                guard let p = pitchOf(id) else { continue }
                if let (_, idx) = open[id] { out[idx].offMs = e.ms }   // re-trigger (repeat) without off
                out.append(ScoreNote(id: id, midi: p, onMs: e.ms, offMs: e.ms, index: out.count))
                open[id] = (e.ms, out.count - 1)
            }
        }
        for (_, (_, idx)) in open { out[idx].offMs = max(out[idx].offMs, durationMs) }
        return out
    }

    /// Map a quarter-note position (performance order) to score milliseconds by interpolating the timemap.
    public func ms(atQuarters q: Double) -> Double {
        guard let first = events.first else { return 0 }
        if q <= first.qstamp { return first.ms }
        var lo = 0, hi = events.count - 1
        while lo < hi { let mid = (lo + hi + 1) / 2; if events[mid].qstamp <= q { lo = mid } else { hi = mid - 1 } }
        let a = events[lo]
        guard lo + 1 < events.count else {
            // extrapolate at the last tempo
            let tempo = events.last(where: { $0.tempo != nil })?.tempo ?? baseTempo
            return a.ms + (q - a.qstamp) * 60000 / tempo
        }
        let b = events[lo + 1]
        let span = b.qstamp - a.qstamp
        return span > 0 ? a.ms + (b.ms - a.ms) * (q - a.qstamp) / span : a.ms
    }

    /// Measure starts (ms) in performance order, for count-in and A–B loops.
    public var measureStarts: [Double] { events.filter { $0.measureOn != nil }.map(\.ms) }
}
