import AppKit
import FluteCore
import FluteEngine
import Observation

/// Everything about the piece on screen: score layout, playback, follow mode, practice settings.
@MainActor @Observable
final class PieceModel {
    enum Source { case library(LibraryStore), user(mei: String, accompaniment: Data?, meta: String) }
    enum LoadState: Equatable { case loading, ready, failed(String) }
    enum Mode: String { case play, follow }

    unowned let app: AppModel
    let work: WorkSummary
    let source: Source
    let stableKey: String
    private(set) var versions: [VersionInfo] = []
    private(set) var version: VersionInfo?
    private(set) var state: LoadState = .loading
    var settings: PieceSettings { didSet { if settings != oldValue { app.user.save(settings, for: stableKey) } } }

    private(set) var mode: Mode = .play
    private(set) var phase: PlaybackEngine.Phase = .idle
    private(set) var isPlaying = false
    private(set) var isFollowing = false
    private(set) var currentIndex: Int?
    private(set) var startIndex: Int?
    private(set) var loopA: Int?
    private(set) var loopB: Int?
    var showFingering = false
    var showTempoPopover = false
    var showTransposePopover = false
    private(set) var pageCount = 0
    private(set) var visiblePages: [Int] = []
    private(set) var followLevel = 0.0
    private(set) var followHearing = false
    private(set) var followLost = false
    private(set) var outOfRange = 0
    private(set) var meter = "4/4"
    private(set) var baseTempo = 120.0
    private(set) var lowest = 0
    private(set) var highest = 0
    private(set) var layoutMs = 0.0
    var lastError: String?
    private(set) var flaggedMeasures: [String] = []
    private(set) var sourcePDF: URL?
    var showSource = false

    let bridge = ScoreBridge()
    @ObservationIgnored private var session: ScoreSession?
    @ObservationIgnored private let queue = DispatchQueue(label: "FluteBook.score", qos: .userInitiated)
    @ObservationIgnored private(set) var notes: [ScoreNote] = []
    @ObservationIgnored private var pageOfNote: [String: Int] = [:]
    @ObservationIgnored private var accompaniment: MIDIFile?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var follow: FollowEngine?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var lastSize: ScoreSession.Layout?
    @ObservationIgnored private var spread = 2
    @ObservationIgnored private var generation = 0
    /// Start by itself once laid out (playlist play-through).
    @ObservationIgnored var autoplayMode: Mode?
    @ObservationIgnored private var followEndPending = false
    @ObservationIgnored private var preparedGeneration = -1

    init(app: AppModel, work: WorkSummary, source: Source) {
        self.app = app
        self.work = work
        self.source = source
        let key: String
        if case .library(let lib) = source { key = lib.stableKey(work) } else { key = "user:\(-work.id)" }
        stableKey = key
        var s = app.user.settings(for: key)
        if s == PieceSettings(), case .library(let lib) = source {
            // settings saved under another version's key (before a library rebuild changed the main version)
            for k in lib.allKeys(work).dropFirst() where app.user.settings(for: k) != PieceSettings() { s = app.user.settings(for: k); break }
        }
        if s.viewMode.isEmpty { s.viewMode = app.settings.defaultView }
        settings = s
        if case .library(let lib) = source {
            versions = lib.versions(work: work.id)
            version = versions.first { LibraryStore.versionKey($0) == s.versionKey } ?? versions.first
        }
        if case .user(_, _, let meta) = source, let d = meta.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            flaggedMeasures = (obj["flagged_measures"] as? [Any])?.map { "\($0)" } ?? []
        }
        if case .user = source, let piece = app.user.piece(-work.id)?.piece, piece.origin == "omr" {
            sourcePDF = URL(fileURLWithPath: piece.sourcePath)
        }
        bridge.onSize = { [weak self] w, h, spread, mode in self?.viewportChanged(w: w, h: h, spread: spread, mode: mode) }
        bridge.onTapNote = { [weak self] id in self?.tapNote(id: id) }
        bridge.onVisible = { [weak self] v in self?.visiblePages = v }
        bridge.onReady = { [weak self] n in self?.pageCount = n }
        load()
    }

    var title: String { work.title }
    var composer: String { work.composer }
    var hasAccompaniment: Bool { accompaniment != nil }
    var noteCount: Int { notes.count }
    var tempoBPM: Int { Int((baseTempo * settings.tempoFactor).rounded()) }
    var isCompound: Bool {
        let p = meter.split(separator: "/").compactMap { Int($0) }
        return p.count == 2 && p[1] == 8 && p[0] % 3 == 0 && p[0] >= 6
    }
    var tempoLabel: String {
        isCompound ? "♩. = \(Int((baseTempo * settings.tempoFactor / 1.5).rounded()))" : "♩ = \(tempoBPM)"
    }
    var displayedNote: ScoreNote? {
        guard !notes.isEmpty else { return nil }
        return notes[min(notes.count - 1, currentIndex ?? startIndex ?? 0)]
    }

    // MARK: loading

    private func load() {
        state = .loading
        generation += 1
        let gen = generation
        let transpose = settings.transpose
        let src = source
        let versionID = version?.id
        // the library's tempo for this version (used for its listed duration); applied only if the MEI has none
        let tempo = version?.tempo
        queue.async { [weak self] in
            var mei: String?, acc: Data?
            switch src {
            case .library(let lib):
                if let vid = versionID, let s = lib.score(version: vid) { mei = s.mei; acc = s.accompaniment }
            case .user(let m, let a, _): mei = m; acc = a
            }
            guard let mei else {
                DispatchQueue.main.async { self?.state = .failed("This score couldn't be read.") }
                return
            }
            do {
                let session = try ScoreSession(mei: mei, transpose: transpose, defaultTempo: tempo)
                let midi = acc.flatMap { try? MIDIFile(data: $0) }
                DispatchQueue.main.async {
                    guard let self, gen == self.generation else { return }
                    self.session = session
                    self.accompaniment = midi
                    self.adoptNotes(session)
                    self.state = .ready
                    if let l = self.lastSize { self.relayout(l) } else { self.bridge.remeasure() }
                }
            } catch {
                DispatchQueue.main.async { self?.state = .failed(error.localizedDescription) }
            }
        }
    }

    private func adoptNotes(_ s: ScoreSession) {
        notes = s.notes
        baseTempo = s.timemap.baseTempo
        meter = version?.meter.isEmpty == false ? version!.meter : "4/4"
        let pitches = notes.map(\.midi)
        lowest = pitches.min() ?? 0
        highest = pitches.max() ?? 0
        outOfRange = pitches.filter { !Pitch.fluteRange.contains($0) }.count
        preparedGeneration = -1
    }

    private func viewportChanged(w: Double, h: Double, spread: Int, mode: String) {
        self.spread = spread
        let l = ScoreSession.Layout(pageWidthPx: w, pageHeightPx: h, zoom: settings.zoom,
                                    mode: mode == "scroll" ? .scroll : .spread)
        if l == lastSize, pageCount > 0 { return }
        lastSize = l
        if session != nil { relayout(l) }
    }

    private func relayout(_ l: ScoreSession.Layout) {
        guard let session else { return }
        let gen = generation
        let spread = self.spread
        queue.async { [weak self] in
            let t0 = CACurrentMediaTime()
            var pages = session.layout(l)
            var used = spread
            if l.mode == .spread && spread == 2 && pages.count == 1 {
                // a one-page piece gets the whole window rather than half of it
                var full = l
                full.pageWidthPx = l.pageWidthPx * 2 + 28
                pages = session.layout(full)
                used = 1
            }
            let map = session.pageOfNote
            let ms = (CACurrentMediaTime() - t0) * 1000
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                self.pageOfNote = map
                self.pageCount = pages.count
                self.layoutMs = ms
                self.bridge.setPages(pages, mode: l.mode.rawValue, spread: used)
                if !self.flaggedMeasures.isEmpty { self.bridge.call("fb.flag(\(ScoreBridge.json(self.flaggedMeasures)))") }
                if let i = self.currentIndex ?? self.startIndex, i < self.notes.count {
                    if self.startIndex != nil { self.bridge.markStart(self.notes[self.startIndex!].id) }
                    self.bridge.highlight(self.currentIndex.map { self.notes[$0].id }, page: self.pageOfNote[self.notes[i].id])
                }
                self.startAutoplayIfNeeded()
            }
        }
    }

    // MARK: settings that change the layout

    func setViewMode(_ mode: String) {
        guard settings.viewMode != mode else { return }
        settings.viewMode = mode
        lastSize = nil
        bridge.setMode(mode)
    }

    func zoom(by delta: Double) {
        let z = min(2.0, max(0.6, (settings.zoom + delta) * 100).rounded() / 100)
        guard z != settings.zoom else { return }
        settings.zoom = z
        if var l = lastSize { l.zoom = z; lastSize = l; relayout(l) }
    }

    func setTranspose(_ semitones: Int) {
        let t = max(-24, min(24, semitones))
        guard t != settings.transpose, let session else { return }
        let wasPlaying = isPlaying
        stopAll()
        settings.transpose = t
        generation += 1
        let gen = generation
        queue.async { [weak self] in
            try? session.load(transpose: t)
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                self.adoptNotes(session)
                if let l = self.lastSize { self.relayout(l) }
                if wasPlaying { self.play() }
            }
        }
    }

    func selectVersion(_ v: VersionInfo) {
        guard v.id != version?.id else { return }
        stopAll()
        version = v
        settings.versionKey = LibraryStore.versionKey(v)
        currentIndex = nil; startIndex = nil; loopA = nil; loopB = nil
        session = nil
        load()
    }

    // MARK: transport

    func togglePlay() { isPlaying || isFollowing ? pause() : (mode == .follow ? startFollow() : play()) }

    func play() {
        guard state == .ready, !notes.isEmpty else { return }
        app.cancelUpNext()
        stopFollow()
        let engine: PlaybackEngine
        do { engine = try app.playback() } catch { lastError = "Audio is unavailable: \(error.localizedDescription)"; return }
        if preparedGeneration != generation {
            engine.prepare(notes: notes, timemap: session!.timemap, accompaniment: accompaniment, meter: meter, transpose: settings.transpose)
            preparedGeneration = generation
        }
        engine.onPhaseChange = { [weak self] p in self?.phase = p }
        engine.onFinished = { [weak self] in self?.finished() }
        var o = PlaybackEngine.Options()
        o.tempoFactor = settings.tempoFactor
        o.accompaniment = settings.accompaniment && accompaniment != nil
        o.metronome = settings.metronome
        o.melody = settings.melody
        o.countInBars = app.settings.countInBars
        var from = 0.0
        let resuming = currentIndex != nil
        if let a = loopA, let b = loopB, a < notes.count, b < notes.count {
            o.loop = notes[a].onMs...notes[b].offMs
            from = notes[a].onMs
        } else if let i = currentIndex ?? startIndex, i < notes.count {
            from = notes[i].onMs
        }
        o.getReadyMs = resuming ? 0 : app.settings.getReadySeconds * 1000
        engine.play(fromScoreMs: from, options: o, leadIn: true)
        isPlaying = true
        phase = o.getReadyMs > 0 ? .getReady(remainingMs: o.getReadyMs) : .countIn(beat: 1, of: max(1, o.countInBars))
        beginActivity()
        startTimer()
    }

    func pause() {
        if isPlaying { (try? app.playback())?.stop() }
        stopFollow()
        isPlaying = false
        phase = .idle
        stopTimer()
        endActivity()
    }

    func stopAll() { pause() }

    func restart() {
        pause()
        currentIndex = nil
        startIndex = nil
        bridge.markStart(nil)
        bridge.highlight(nil, page: nil)
        bridge.goto(page: 1)
    }

    /// The restart button / R: back to the first bar; if the music was going, start again from there.
    func restartFromBeginning() {
        let wasPlaying = isPlaying, wasFollowing = isFollowing
        restart()
        if wasPlaying { play() } else if wasFollowing { startFollow() }
    }

    private func finished() {
        isPlaying = false
        phase = .idle
        stopTimer()
        endActivity()
        currentIndex = nil
        bridge.highlight(nil, page: nil)
        app.pieceFinished(self)
    }

    func startAutoplayIfNeeded() {
        guard let m = autoplayMode, state == .ready, pageCount > 0 else { return }
        autoplayMode = nil
        setMode(m)
        m == .follow ? startFollow() : play()
    }

    /// Change tempo; keeps playing from the current note without a new count-in.
    func setTempo(_ factor: Double) {
        let f = min(2.0, max(0.25, (factor * 100).rounded() / 100))
        guard f != settings.tempoFactor else { return }
        settings.tempoFactor = f
        if isPlaying, let engine = try? app.playback() {
            var o = PlaybackEngine.Options()
            o.tempoFactor = f
            o.accompaniment = settings.accompaniment && accompaniment != nil
            o.metronome = settings.metronome
            o.melody = settings.melody
            if let a = loopA, let b = loopB { o.loop = notes[a].onMs...notes[b].offMs }
            let from = engine.scorePositionMs() ?? currentIndex.map { notes[$0].onMs } ?? 0
            engine.play(fromScoreMs: from, options: o, leadIn: false)
        }
    }
    func nudgeTempo(_ steps: Int) { setTempo(settings.tempoFactor + 0.05 * Double(steps)) }

    func setAccompaniment(_ on: Bool) { settings.accompaniment = on; restartIfPlaying() }
    func setMetronome(_ on: Bool) { settings.metronome = on; restartIfPlaying() }
    func setMelody(_ on: Bool) { settings.melody = on; restartIfPlaying() }
    private func restartIfPlaying() {
        guard isPlaying, let engine = try? app.playback() else { return }
        let pos = engine.scorePositionMs()
        var o = PlaybackEngine.Options()
        o.tempoFactor = settings.tempoFactor
        o.accompaniment = settings.accompaniment && accompaniment != nil
        o.metronome = settings.metronome
        o.melody = settings.melody
        if let a = loopA, let b = loopB { o.loop = notes[a].onMs...notes[b].offMs }
        engine.play(fromScoreMs: pos ?? 0, options: o, leadIn: false)
    }

    func setMode(_ m: Mode) {
        guard m != mode else { return }
        pause()
        mode = m
    }

    func turnPage(_ delta: Int) { bridge.turn(delta) }

    // MARK: notes, start marker, loop

    func tapNote(id: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        tapNote(index: i)
    }

    func tapNote(index i: Int) {
        guard i >= 0, i < notes.count else { return }
        if isFollowing { follow?.jump(to: i); return }
        let wasPlaying = isPlaying
        if wasPlaying { pause() }
        startIndex = i
        currentIndex = nil
        bridge.markStart(notes[i].id)
        bridge.highlight(nil, page: nil)
        if wasPlaying { play() }
    }

    func setLoopStart() {
        let i = currentIndex ?? startIndex ?? 0
        loopA = i
        if let b = loopB, b <= i { loopB = nil }
        app.showToast("Loop start set")
    }
    func setLoopEnd() {
        let i = currentIndex ?? startIndex ?? max(0, notes.count - 1)
        if loopA == nil { loopA = 0 }
        guard i > (loopA ?? 0) else { app.showToast("Loop end must come after the start"); return }
        loopB = i
        app.showToast("Looping bars \(barLabel(loopA!))–\(barLabel(i))")
        if isPlaying { pause(); currentIndex = nil; play() }
    }
    func clearLoop() { loopA = nil; loopB = nil; app.showToast("Loop cleared") }
    var hasLoop: Bool { loopA != nil && loopB != nil }

    func barLabel(_ noteIndex: Int) -> String {
        guard let s = session, noteIndex < notes.count else { return "?" }
        let starts = s.timemap.measureStarts
        let on = notes[noteIndex].onMs
        let bar = starts.lastIndex(where: { $0 <= on + 0.5 }).map { $0 + 1 } ?? 1
        return String(bar)
    }

    // MARK: follow mode

    func startFollow() {
        guard state == .ready, !notes.isEmpty else { return }
        app.cancelUpNext()
        followEndPending = false
        if isPlaying { (try? app.playback())?.stop(); isPlaying = false }
        let input: FollowEngine.Input
        if let f = app.options.audioInputFile { input = .file(f) }
        else if AudioPolicy.isSilent { lastError = "Follow needs the microphone, which is off in silent mode."; return }
        else { input = .microphone }
        let begin = { [weak self] in
            guard let self else { return }
            let f = FollowEngine(notes: self.notes, input: input, startIndex: (self.currentIndex ?? self.startIndex).map { max(0, $0 - 1) })
            f.sensitivity = self.app.settings.followSensitivity
            f.onUpdate = { [weak self] u in
                guard let self else { return }
                self.followLevel = u.level
                self.followHearing = u.hearing
                self.followLost = u.state.lost
            }
            do { try f.start() } catch { self.lastError = error.localizedDescription; return }
            self.follow = f
            self.isFollowing = true
            self.beginActivity()
            self.startTimer()
        }
        if case .microphone = input {
            FollowEngine.requestMicrophone { ok in
                if ok { begin() } else { self.lastError = "FluteBook needs microphone access to follow you. Turn it on in System Settings › Privacy & Security › Microphone." }
            }
        } else { begin() }
    }

    private func stopFollow() {
        follow?.stop()
        follow = nil
        if isFollowing { isFollowing = false; stopTimer(); endActivity() }
        followLevel = 0; followHearing = false; followLost = false
    }

    // MARK: cursor

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }

    private func tick() {
        let pos: Double?
        if isPlaying { pos = (try? app.playback())?.scorePositionMs() }
        else if isFollowing { pos = follow?.cursorScoreMs() }
        else { pos = nil }
        guard let pos, let i = noteIndex(at: pos, in: notes) else { return }
        if i != currentIndex {
            currentIndex = i
            let n = notes[i]
            bridge.highlight(n.id, page: pageOfNote[n.id])
            // Follow reached the last note: give the player time to hold it, then the piece is over
            if isFollowing && i == notes.count - 1 && !followEndPending {
                followEndPending = true
                let hold = max(2.0, (n.offMs - n.onMs) / 1000 / settings.tempoFactor + 1.0)
                DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self] in
                    guard let self, self.followEndPending, self.isFollowing, self.currentIndex == self.notes.count - 1 else {
                        self?.followEndPending = false
                        return
                    }
                    self.followEndPending = false
                    self.pause()
                    self.app.pieceFinished(self)
                }
            }
        }
    }

    private func beginActivity() {
        guard activity == nil else { return }
        var opts: ProcessInfo.ActivityOptions = [.userInitiated, .latencyCritical]
        if !app.options.isAutomation { opts.insert(.idleDisplaySleepDisabled) }   // hands are on the flute
        activity = ProcessInfo.processInfo.beginActivity(options: opts, reason: "Playing music")
    }
    private func endActivity() {
        if let a = activity { ProcessInfo.processInfo.endActivity(a) }
        activity = nil
    }

    func close() { stopAll() }

    func page(of noteID: String) -> Int { pageOfNote[noteID] ?? 0 }

    // MARK: automation snapshot

    var snapshot: [String: Any] {
        [
            "title": work.title, "composer": work.composer, "state": "\(state)", "version": version?.id ?? 0,
            "versions": versions.count, "pages": pageCount, "visiblePages": visiblePages, "notes": notes.count,
            "currentIndex": currentIndex ?? -1, "startIndex": startIndex ?? -1, "playing": isPlaying, "following": isFollowing,
            "phase": "\(phase)", "tempoFactor": settings.tempoFactor, "tempo": tempoLabel, "transpose": settings.transpose,
            "zoom": settings.zoom, "view": settings.viewMode, "mode": mode.rawValue, "loopA": loopA ?? -1, "loopB": loopB ?? -1,
            "fingering": showFingering, "displayedMidi": displayedNote?.midi ?? -1,
            "displayedName": displayedNote.map { Pitch.name($0.midi, naming: app.settings.noteNaming) } ?? "",
            "keyLabel": version.map { Pitch.keyName($0.key, naming: app.settings.noteNaming) } ?? "", "layoutMs": layoutMs,
            "followLost": followLost, "followLevel": followLevel, "accompaniment": hasAccompaniment,
            "outOfRange": outOfRange, "error": lastError ?? "", "favorite": app.isFavorite(work), "melody": settings.melody,
        ]
    }
}
