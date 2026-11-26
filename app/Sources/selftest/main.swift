import Foundation
import FluteCore
import FluteEngine

// Library-wide sweep: open N random playable works exactly as the app does and check each one.
//   swift run -c release selftest <library.sqlite> [count] [seed]
// Silent by construction (process locked silent; audio rendered offline).
AudioPolicy.lockSilent()
for sig in [SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGTRAP] { signal(sig) { s in _exit(128 + s) } }

let args = CommandLine.arguments
let lib = try LibraryStore(url: URL(fileURLWithPath: args.count > 1 ? args[1] : LibraryStore.defaultURL.path))
let count = args.count > 2 ? Int(args[2]) ?? 200 : 200
let seed = args.count > 3 ? Int(args[3]) ?? 1 : 1
let works = lib.randomInteractive(count, seed: seed)
let engine = try PlaybackEngine(output: .silent)
engine.realtimePacing = false
engine.captureRendered = true

struct Issue: Codable { var work: Int; var title: String; var problem: String }
var issues: [Issue] = []
var times: [Double] = []
var pagesHist: [Int: Int] = [:]
var durRatios: [Double] = []       // played length / listed length (both at the library's tempo)
let t0 = Date()
for (n, w) in works.enumerated() {
    func fail(_ p: String) { issues.append(Issue(work: w.id, title: w.title, problem: p)) }
    guard let v = lib.versions(work: w.id).first else { fail("no versions"); continue }
    guard let s = lib.score(version: v.id) else { fail("blob unreadable"); continue }
    let start = Date()
    // exactly as the app loads it: the version's practice tempo applies when the score has none
    guard let session = try? ScoreSession(mei: s.mei, defaultTempo: v.tempo) else { fail("Verovio load failed"); continue }
    if let listed = w.seconds, listed > 1 {
        let played = session.durationMs / 1000     // the whole score, as listed (trailing rests included)
        let r = played / listed
        durRatios.append(r)
        if r < 0.67 || r > 1.5 { fail("duration mismatch: listed \(Int(listed)) s, plays \(Int(played)) s") }
    }
    if session.notes.isEmpty { fail("no notes"); continue }
    let pages = session.layout(.init(pageWidthPx: 640, pageHeightPx: 820, zoom: 1, mode: .spread))
    times.append(Date().timeIntervalSince(start) * 1000)
    pagesHist[pages.count, default: 0] += 1
    if pages.contains(where: { p in !["class=\"note", "class=\"rest", "class=\"mRest", "class=\"multiRest", "class=\"mSpace"].contains { p.contains($0) } }) { fail("empty page") }
    let ids = Set(session.notes.map(\.id))
    let missing = ids.filter { session.pageOfNote[$0] == nil }
    if !missing.isEmpty { fail("\(missing.count) notes not on any page") }
    var prev = -1.0
    for note in session.notes {
        if note.onMs < prev - 0.5 { fail("onsets not monotonic at \(note.index)"); break }
        if note.offMs <= note.onMs { fail("non-positive duration at \(note.index)"); break }
        prev = note.onMs
    }
    let outOfRange = session.notes.filter { !Pitch.fluteRange.contains($0.midi) }.count
    if outOfRange * 10 > session.notes.count { fail("\(outOfRange)/\(session.notes.count) notes outside the flute range") }
    if n % 10 == 0 {
        // render the first ~3 s offline and make sure something sounds
        let acc = s.accompaniment.flatMap { try? MIDIFile(data: $0) }
        engine.prepare(notes: session.notes, timemap: session.timemap, accompaniment: acc, meter: v.meter, transpose: 0)
        var o = PlaybackEngine.Options()
        o.getReadyMs = 0; o.countInBars = 0; o.loop = 0...min(3000, session.durationMs)
        engine.play(fromScoreMs: 0, options: o, leadIn: false)
        let deadline = Date().addingTimeInterval(5)
        while (engine.scorePositionMs() ?? 0) < min(2500, session.durationMs * 0.9) && Date() < deadline { usleep(2000) }
        engine.stop()
        let r = engine.rendered
        let rms = r.isEmpty ? 0 : sqrt(r.reduce(0) { $0 + Double($1 * $1) } / Double(r.count))
        if rms < 0.002 { fail("silent playback (rms \(rms))") }
    }
    if (n + 1) % 100 == 0 { FileHandle.standardError.write("\(n + 1)/\(works.count)\n".data(using: .utf8)!) }
}
times.sort()
func pct(_ p: Double) -> Double { times.isEmpty ? 0 : times[min(times.count - 1, Int(Double(times.count) * p))] }
let report: [String: Any] = [
    "checked": works.count, "issues": issues.count, "seconds": Date().timeIntervalSince(t0),
    "open_ms_p50": pct(0.5), "open_ms_p95": pct(0.95), "open_ms_max": times.last ?? 0,
    "pages": pagesHist.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" },
    "duration_ratio_p05_p50_p95": { let r = durRatios.sorted(); return r.isEmpty ? [] : [0.05, 0.5, 0.95].map { (r[min(r.count - 1, Int(Double(r.count) * $0))] * 100).rounded() / 100 } }(),
    "duration_within_15pct": durRatios.isEmpty ? 0 : Double(durRatios.filter { abs($0 - 1) <= 0.15 }.count) / Double(durRatios.count),
]
print(String(data: try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)!)
var kinds: [String: Int] = [:]
for i in issues { kinds[i.problem.replacingOccurrences(of: #"[0-9.]+"#, with: "N", options: .regularExpression), default: 0] += 1 }
for (k, n) in kinds.sorted(by: { $0.value > $1.value }) { print("KIND \(n)\t\(k)") }
for i in issues.prefix(60) { print("ISSUE \(i.work)\t\(i.title)\t\(i.problem)") }
exit(0)
