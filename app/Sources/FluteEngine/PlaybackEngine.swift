import AVFoundation
import Foundation
import FluteCore

/// Plays the flute line (+ optional accompaniment and metronome) and keeps the score clock for the cursor.
///
/// Output `.speakers` plays through the default device. Output `.silent` renders offline (manual rendering mode):
/// nothing reaches the speakers, the clock advances in real time, and the audio can be captured for verification.
public final class PlaybackEngine: @unchecked Sendable {
    public enum Output: Equatable { case speakers, silent }
    public enum Phase: Equatable { case idle, getReady(remainingMs: Double), countIn(beat: Int, of: Int), playing }

    public struct Options: Equatable {
        public var tempoFactor = 1.0
        public var melody = true
        public var accompaniment = true
        public var metronome = false
        public var getReadyMs = 3000.0
        public var countInBars = 1
        public var loop: ClosedRange<Double>? = nil   // score ms
        public init() {}
    }

    public let output: Output
    public private(set) var phase: Phase = .idle
    public var onPhaseChange: ((Phase) -> Void)?
    public var onFinished: (() -> Void)?
    /// When set in silent mode, rendered audio is accumulated here (mono Float) for verification.
    public var captureRendered = false
    /// Silent mode only: false renders as fast as possible (library self-test sweeps).
    public var realtimePacing = true
    public private(set) var rendered: [Float] = []

    private let engine = AVAudioEngine()
    private let flute = AVAudioUnitSampler()
    private let click = AVAudioUnitSampler()
    private var accomp: [AVAudioUnitSampler] = []
    private let sampleRate = 48_000.0
    private let lock = NSLock()
    /// Gain applied after the main mixer (realtime only). Tests set 0 to run the real device path inaudibly.
    private let gate = AVAudioMixerNode()

    // prepared piece
    private var notes: [ScoreNote] = []
    private var timemap: Timemap?
    private var accompaniment: MIDIFile?
    private var beatQuarters = 1.0
    private var beatsPerBar = 4
    private var transpose = 0

    // running state
    private struct Event { var wallMs: Double; var sampler: Int; var note: UInt8; var velocity: UInt8; var on: Bool }
    private var events: [Event] = []
    private var nextEvent = 0
    private var startScoreMs = 0.0
    private var leadMs = 0.0
    private var options = Options()
    private var startHost = 0.0
    private var paceOrigin = 0.0
    private var renderedFrames: Int64 = 0
    private var running = false
    private var thread: Thread?
    private var sounding: Set<Int> = []   // sampler<<8 | note

    static let gsBank = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")

    public init(output requested: Output) throws {
        // Fail closed: once the process is locked silent, nothing can reach the speakers.
        let output: Output = AudioPolicy.isSilent ? .silent : requested
        self.output = output
        engine.attach(flute)
        engine.attach(click)
        engine.attach(gate)
        engine.disconnectNodeOutput(engine.mainMixerNode)
        engine.connect(engine.mainMixerNode, to: gate, format: nil)
        engine.connect(gate, to: engine.outputNode, format: nil)
        engine.connect(flute, to: engine.mainMixerNode, format: nil)
        engine.connect(click, to: engine.mainMixerNode, format: nil)
        for _ in 0..<6 {
            let s = AVAudioUnitSampler()
            engine.attach(s)
            engine.connect(s, to: engine.mainMixerNode, format: nil)
            accomp.append(s)
        }
        if output == .silent {
            let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
            try engine.enableManualRenderingMode(.offline, format: fmt, maximumFrameCount: 512)
        }
        try loadInstrument(flute, program: 73)
        try? click.loadSoundBankInstrument(at: Self.gsBank, program: 0, bankMSB: UInt8(kAUSampler_DefaultPercussionBankMSB), bankLSB: 0)
        for s in accomp { try? loadInstrument(s, program: 0) }
        flute.volume = 1.0
        click.volume = 0.8
        engine.mainMixerNode.outputVolume = 0.9
        engine.prepare()
        try engine.start()
    }

    deinit { stop(); engine.mainMixerNode.removeTap(onBus: 0); engine.stop() }

    /// Realtime self-check: silence the output stage and capture the mix just before it.
    public func muteOutputAndCapture() {
        gate.outputVolume = 0
        rendered.removeAll()
        let fmt = engine.mainMixerNode.outputFormat(forBus: 0)
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, _ in
            guard let self, let ch = buf.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength)))
            self.lock.lock(); self.rendered.append(contentsOf: samples); self.lock.unlock()
        }
    }
    public var renderedSampleRate: Double { output == .silent ? sampleRate : engine.mainMixerNode.outputFormat(forBus: 0).sampleRate }

    private func loadInstrument(_ s: AVAudioUnitSampler, program: UInt8) throws {
        try s.loadSoundBankInstrument(at: Self.gsBank, program: program, bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB), bankLSB: 0)
    }

    /// Prepare a piece. `meter` like "6/8" decides the metronome beat.
    public func prepare(notes: [ScoreNote], timemap: Timemap, accompaniment: MIDIFile?, meter: String, transpose: Int) {
        stop()
        lock.lock(); defer { lock.unlock() }
        self.notes = notes
        self.timemap = timemap
        self.accompaniment = accompaniment
        self.transpose = transpose
        let parts = meter.split(separator: "/").compactMap { Int($0) }
        if parts.count == 2, parts[1] > 0 {
            let (b, u) = (parts[0], parts[1])
            if u == 8 && b % 3 == 0 && b >= 6 { beatQuarters = 1.5; beatsPerBar = b / 3 }
            else if u == 8 && b == 3 { beatQuarters = 1.5; beatsPerBar = 1 }
            else { beatQuarters = 4.0 / Double(u); beatsPerBar = max(1, b) }
        } else { beatQuarters = 1; beatsPerBar = 4 }
        // assign accompaniment programs per channel
        if let acc = accompaniment {
            var programByChannel: [UInt8: UInt8] = [:]
            for p in acc.programs where programByChannel[p.channel] == nil { programByChannel[p.channel] = p.program }
            let channels = Array(Set(acc.notes.map(\.channel))).sorted().prefix(accomp.count)
            for (i, ch) in channels.enumerated() {
                let prog = programByChannel[ch] ?? 0
                try? loadInstrument(accomp[i], program: ch == 9 ? 0 : prog)
            }
        }
    }

    public var beatMs: Double { 60000.0 / (timemap?.baseTempo ?? 120) * beatQuarters }

    // MARK: transport

    public func play(fromScoreMs: Double, options: Options, leadIn: Bool = true) {
        stop()
        lock.lock()
        self.options = options
        startScoreMs = max(0, fromScoreMs)
        let tf = max(0.1, options.tempoFactor)
        let countInMs = leadIn ? Double(options.countInBars * beatsPerBar) * beatMs / tf : 0
        leadMs = (leadIn ? options.getReadyMs : 0) + countInMs
        events = buildEvents(countInMs: countInMs, getReadyMs: leadIn ? options.getReadyMs : 0)
        nextEvent = 0
        renderedFrames = 0
        if output == .silent { rendered.removeAll() }
        startHost = CACurrentMediaTime()
        running = true
        lock.unlock()
        let t = Thread { [weak self] in self?.drive() }
        t.qualityOfService = .userInteractive
        t.name = "FluteBook.playback"
        thread = t
        t.start()
    }

    public func stop() {
        lock.lock()
        running = false
        lock.unlock()
        while let t = thread, !t.isFinished { usleep(500) }
        thread = nil
        allNotesOff()
        setPhase(.idle)
    }

    public var isPlaying: Bool { lock.lock(); defer { lock.unlock() }; return running }

    /// Elapsed wall ms since play() (sample clock when silent).
    private func elapsedMs() -> Double {
        output == .silent ? Double(renderedFrames) / sampleRate * 1000 : (CACurrentMediaTime() - startHost) * 1000
    }

    /// Current score position (ms) for the cursor, or nil before the music starts.
    public func scorePositionMs() -> Double? {
        lock.lock(); defer { lock.unlock() }
        guard running else { return nil }
        let e = elapsedMs()
        guard e >= leadMs else { return nil }
        return startScoreMs + (e - leadMs) * max(0.1, options.tempoFactor)
    }

    // MARK: scheduling

    private func buildEvents(countInMs: Double, getReadyMs: Double) -> [Event] {
        guard let tm = timemap else { return [] }
        let tf = max(0.1, options.tempoFactor)
        let endScore = options.loop?.upperBound ?? tm.durationMs
        func wall(_ scoreMs: Double) -> Double { leadMs + (scoreMs - startScoreMs) / tf }
        var ev: [Event] = []
        // count-in clicks (only when a count-in was requested for this start)
        let beats = countInMs > 0 ? beatsPerBar * options.countInBars : 0
        for b in 0..<beats {
            let w = getReadyMs + Double(b) * beatMs / tf
            ev.append(Event(wallMs: w, sampler: 1, note: b % beatsPerBar == 0 ? 76 : 77, velocity: 100, on: true))
            ev.append(Event(wallMs: w + 60, sampler: 1, note: b % beatsPerBar == 0 ? 76 : 77, velocity: 0, on: false))
        }
        if options.melody {
            for n in notes where n.onMs >= startScoreMs - 1 && n.onMs < endScore {
                let note = UInt8(clamping: n.midi)
                let off = min(n.offMs, endScore)
                ev.append(Event(wallMs: wall(n.onMs), sampler: 0, note: note, velocity: 92, on: true))
                ev.append(Event(wallMs: max(wall(n.onMs) + 30, wall(off) - 8), sampler: 0, note: note, velocity: 0, on: false))
            }
        }
        if options.accompaniment, let acc = accompaniment {
            let channels = Array(Set(acc.notes.map(\.channel))).sorted().prefix(accomp.count)
            let idx = Dictionary(uniqueKeysWithValues: channels.enumerated().map { ($1, $0) })
            for e in acc.notes {
                guard let si = idx[e.channel] else { continue }
                let s = tm.ms(atQuarters: e.quarters)
                guard s >= startScoreMs - 1, s <= endScore else { continue }
                let pitch = e.channel == 9 ? Int(e.note) : Int(e.note) + transpose
                ev.append(Event(wallMs: wall(s), sampler: 2 + si, note: UInt8(clamping: max(0, min(127, pitch))),
                                velocity: e.on ? UInt8(Double(e.velocity) * 0.75) : 0, on: e.on))
            }
        }
        if options.metronome {
            var q = 0.0
            let totalQ = tm.events.last?.qstamp ?? 0
            var beatIndex = 0
            while q <= totalQ {
                let s = tm.ms(atQuarters: q)
                if s >= startScoreMs - 1 && s < endScore {
                    let accent = beatIndex % beatsPerBar == 0
                    ev.append(Event(wallMs: wall(s), sampler: 1, note: accent ? 76 : 77, velocity: accent ? 90 : 65, on: true))
                    ev.append(Event(wallMs: wall(s) + 60, sampler: 1, note: accent ? 76 : 77, velocity: 0, on: false))
                }
                q += beatQuarters
                beatIndex += 1
            }
        }
        // a silent marker at the end of the score keeps the clock (and the cursor) running to the end even when
        // everything is muted (flute part off, no accompaniment): the player is playing the part themselves
        // with nothing else sounding, the piece ends with the flute line (not after trailing rest bars of an ensemble part)
        let accompanies = options.accompaniment && accompaniment != nil
        let lastFlute = notes.map(\.offMs).max() ?? endScore
        let endAt = (options.loop == nil && !accompanies) ? min(endScore, lastFlute + beatMs) : endScore
        ev.append(Event(wallMs: wall(max(endAt, startScoreMs)), sampler: -1, note: 0, velocity: 0, on: false))
        ev.sort { $0.wallMs != $1.wallMs ? $0.wallMs < $1.wallMs : (!$0.on && $1.on) }
        return ev
    }

    private func fire(_ e: Event) {
        guard e.sampler >= 0 else { return }      // end-of-score marker
        let sampler: AVAudioUnitSampler = e.sampler == 0 ? flute : e.sampler == 1 ? click : accomp[e.sampler - 2]
        let key = e.sampler << 8 | Int(e.note)
        if e.on {
            sampler.startNote(e.note, withVelocity: e.velocity, onChannel: 0)
            sounding.insert(key)
        } else {
            sampler.stopNote(e.note, onChannel: 0)
            sounding.remove(key)
        }
    }

    private func allNotesOff() {
        for key in sounding {
            let si = key >> 8, note = UInt8(key & 0xFF)
            let sampler: AVAudioUnitSampler = si == 0 ? flute : si == 1 ? click : accomp[si - 2]
            sampler.stopNote(note, onChannel: 0)
        }
        sounding.removeAll()
    }

    private func setPhase(_ p: Phase) {
        guard p != phase else { return }
        phase = p
        let cb = onPhaseChange
        DispatchQueue.main.async { cb?(p) }
    }

    private func updatePhase(elapsed: Double) {
        let tf = max(0.1, options.tempoFactor)
        let countInMs = Double(options.countInBars * beatsPerBar) * beatMs / tf
        let getReady = leadMs - countInMs
        if elapsed < getReady { setPhase(.getReady(remainingMs: (getReady - elapsed).rounded(.up))) }
        else if elapsed < leadMs {
            let total = options.countInBars * beatsPerBar
            let beat = min(total, Int((elapsed - getReady) / (beatMs / tf)) + 1)
            setPhase(.countIn(beat: beat, of: total))
        } else { setPhase(.playing) }
    }

    private func drive() {
        let block: AVAudioFrameCount = 256
        let buffer = output == .silent ? AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 512) : nil
        lock.lock(); paceOrigin = CACurrentMediaTime(); lock.unlock()
        while true {
            lock.lock()
            guard running else { lock.unlock(); break }
            let now = output == .silent ? Double(renderedFrames + Int64(block)) / sampleRate * 1000 : elapsedMs()
            while nextEvent < events.count && events[nextEvent].wallMs <= now {
                fire(events[nextEvent])
                nextEvent += 1
            }
            updatePhase(elapsed: elapsedMs())
            let finished = nextEvent >= events.count && sounding.isEmpty
            let loop = options.loop
            lock.unlock()
            if output == .silent, let buffer {
                _ = try? engine.renderOffline(block, to: buffer)
                if captureRendered, let ch = buffer.floatChannelData?[0] {
                    rendered.append(contentsOf: UnsafeBufferPointer(start: ch, count: Int(buffer.frameLength)))
                }
                lock.lock(); renderedFrames += Int64(block); lock.unlock()
                // pace to real time so the UI behaves exactly as with speakers
                let target = Double(renderedFrames) / sampleRate
                lock.lock(); let origin = paceOrigin; lock.unlock()
                let ahead = target - (CACurrentMediaTime() - origin)
                if realtimePacing && ahead > 0.002 { usleep(UInt32(ahead * 1_000_000)) }
            } else {
                usleep(1000)
            }
            if finished {
                if let loop {
                    // breathe one beat, then restart the loop
                    usleep(UInt32(beatMs / max(0.1, options.tempoFactor) * 1000))
                    lock.lock()
                    startScoreMs = loop.lowerBound
                    leadMs = 0
                    events = buildEvents(countInMs: 0, getReadyMs: 0)
                    nextEvent = 0
                    startHost = CACurrentMediaTime()
                    paceOrigin = startHost
                    renderedFrames = 0
                    lock.unlock()
                    continue
                }
                lock.lock(); running = false; lock.unlock()
                allNotesOff()
                setPhase(.idle)
                let cb = onFinished
                DispatchQueue.main.async { cb?() }
                break
            }
        }
    }
}
