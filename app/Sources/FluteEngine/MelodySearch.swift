import AVFoundation
import Foundation
import FluteCore

/// Melody index: the opening intervals of each work's main version ("0,2,2,-2,…").
/// Matching is transposition-free (intervals) and tolerates pickups, a wrong note or a missed one.
public final class MelodyIndex: @unchecked Sendable {
    private var workIDs: [Int32] = []
    private var starts: [Int32] = []          // offsets into `flat`
    private var flat: [Int8] = []
    private var boost: [Int32: Float] = [:]   // popularity, for ties

    init(rows: [(Int, String)], boost: [Int: Double] = [:]) {
        for (k, v) in boost { self.boost[Int32(k)] = Float(v) }
        workIDs.reserveCapacity(rows.count)
        starts.reserveCapacity(rows.count + 1)
        flat.reserveCapacity(rows.count * 24)
        for (w, fp) in rows {
            var iv: [Int8] = []
            iv.reserveCapacity(24)
            for part in fp.split(separator: ",") { if let v = Int8(part) { iv.append(v) } }
            guard iv.count >= 6 else { continue }
            workIDs.append(Int32(w))
            starts.append(Int32(flat.count))
            flat.append(contentsOf: iv)
        }
        starts.append(Int32(flat.count))
    }

    public var count: Int { workIDs.count }

    /// Best works for the played pitches, best first. Transposition-free; tolerates a wrong, missing or extra note
    /// (about one in four) and starting up to three notes into the tune.
    public func search(pitches: [Int], limit: Int = 20) -> [(work: Int, distance: Double)] {
        guard pitches.count >= 5 else { return [] }
        let q = zip(pitches.dropFirst(), pitches).map { Int8(clamping: $0 - $1) }
        let n = q.count
        let maxEdits = max(1, Int(Double(n) * 0.3))
        var hits: [(Int, Double)] = []
        var prev = [Int](repeating: 0, count: n + 1)
        var cur = prev
        flat.withUnsafeBufferPointer { f in
            q.withUnsafeBufferPointer { qp in
                for k in 0..<workIDs.count {
                    let s = Int(starts[k]), e = Int(starts[k + 1])
                    let len = e - s
                    var best = Int.max
                    var bestOff = 0
                    for off in 0...min(3, max(0, len - n)) {
                        let m = min(len - off, n + maxEdits)
                        let d = Self.boundedLev(qp, f, s + off, m, maxEdits, &prev, &cur)
                        if d < best || (d == best && off < bestOff) { best = d; bestOff = off }
                        if best == 0 { break }
                    }
                    if best <= maxEdits {
                        hits.append((Int(workIDs[k]), (Double(best) + Double(bestOff) * 0.3) / Double(n)))
                    }
                }
            }
        }
        // one entry per work (several versions may match), then by distance, popular tunes first on ties
        var bestByWork: [Int: Double] = [:]
        for (w, d) in hits where d < (bestByWork[w] ?? .infinity) { bestByWork[w] = d }
        let ranked = bestByWork.sorted {
            if abs($0.value - $1.value) > 1e-9 { return $0.value < $1.value }
            return (boost[Int32($0.key)] ?? 0) > (boost[Int32($1.key)] ?? 0)
        }
        return ranked.prefix(limit).map { (work: $0.key, distance: $0.value) }
    }

    /// Edit distance between the query and the best-matching prefix of `f[from..<from+m]` (the player may stop
    /// anywhere), giving up as soon as it must exceed `bound`. Returns bound + 1 when it does.
    static func boundedLev(_ q: UnsafeBufferPointer<Int8>, _ f: UnsafeBufferPointer<Int8>, _ from: Int, _ m: Int,
                           _ bound: Int, _ prev: inout [Int], _ cur: inout [Int]) -> Int {
        let n = q.count
        // rows: tune positions (0...m); columns: query positions (0...n)
        for j in 0...n { prev[j] = j }
        var best = prev[n]
        if m == 0 { return min(best, bound + 1) }
        for i in 1...m {
            cur[0] = 0 + i
            var rowMin = cur[0]
            let t = f[from + i - 1]
            for j in 1...n {
                let sub = prev[j - 1] + (q[j - 1] == t ? 0 : 1)
                let v = min(sub, prev[j] + 1, cur[j - 1] + 1)
                cur[j] = v
                if v < rowMin { rowMin = v }
            }
            if cur[n] < best { best = cur[n] }
            if rowMin > bound { break }
            swap(&prev, &cur)
        }
        return min(best, bound + 1)
    }

    static func lev(_ a: [Int8], _ b: [Int8]) -> Int {
        var p = [Int](repeating: 0, count: a.count + 1), c = p
        return a.withUnsafeBufferPointer { ap in b.withUnsafeBufferPointer { bp in
            boundedLev(ap, bp, 0, b.count, Int.max - 1, &p, &c)
        } }
    }
}

extension LibraryStore {
    /// Loads the melody index (once; ~0.3 s for the full library).
    public func melodyIndex() -> MelodyIndex {
        let rows = (try? queryRows("SELECT work_id, fingerprint FROM version WHERE fingerprint != ''")) ?? []
        let boosts = (try? queryDoubles("SELECT id, boost FROM work WHERE kind = 'interactive'")) ?? []
        return MelodyIndex(rows: rows, boost: Dictionary(boosts, uniquingKeysWith: { a, _ in a }))
    }
}

/// Listens for a short phrase (microphone, or an audio file in silent tests) and reports the notes heard.
public final class MelodyListener: @unchecked Sendable {
    public enum Input: Equatable { case microphone, file(URL) }
    public var onNote: ((Int) -> Void)?
    public var onLevel: ((Double) -> Void)?
    private let queue = DispatchQueue(label: "FluteBook.listen")
    private var detector: PitchDetector?
    private let segmenter = NoteSegmenter()
    private var engine: AVAudioEngine?
    private var timer: DispatchSourceTimer?
    private var level = 0.0

    public init() {}

    public func start(_ input: Input) throws {
        switch input {
        case .microphone:
            if AudioPolicy.isSilent { throw NSError(domain: "FluteBook", code: 7, userInfo: [NSLocalizedDescriptionKey: "Microphone disabled in silent mode"]) }
            let eng = AVAudioEngine()
            let fmt = eng.inputNode.outputFormat(forBus: 0)
            detector = PitchDetector(sampleRate: fmt.sampleRate)
            eng.inputNode.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, _ in
                guard let self, let ch = buf.floatChannelData?[0] else { return }
                let s = Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength)))
                self.queue.async { self.consume(s) }
            }
            try eng.start()
            engine = eng
        case .file(let url):
            let file = try AVAudioFile(forReading: url)
            let all = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: all)
            let mono = Array(UnsafeBufferPointer(start: all.floatChannelData![0], count: Int(all.frameLength)))
            detector = PitchDetector(sampleRate: file.processingFormat.sampleRate)
            var pos = 0
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 1024 / file.processingFormat.sampleRate, leeway: .milliseconds(1))
            t.setEventHandler { [weak self] in
                guard let self, pos < mono.count else { self?.timer?.cancel(); return }
                let end = min(mono.count, pos + 1024)
                self.consume(Array(mono[pos..<end]))
                pos = end
            }
            timer = t
            t.resume()
        }
    }

    public func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        timer?.cancel()
        timer = nil
    }

    private func consume(_ s: [Float]) {
        guard let det = detector else { return }
        for f in det.process(s) {
            level = level * 0.8 + f.rms * 0.2
            if let o = segmenter.process(f) {
                let cb = onNote
                DispatchQueue.main.async { cb?(o.midi) }
            }
        }
        let l = level, cb = onLevel
        DispatchQueue.main.async { cb?(l) }
    }
}
