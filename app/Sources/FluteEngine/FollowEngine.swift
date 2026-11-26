import AVFoundation
import Foundation
import FluteCore

/// Listens to the flutist (microphone, or an audio file for silent self-tests) and follows the score.
public final class FollowEngine: @unchecked Sendable {
    public enum Input: Equatable { case microphone, file(URL) }
    public struct Update: Sendable { public var state: ScoreFollower.State; public var level: Double; public var hearing: Bool; public var lastMidi: Int? }

    public let input: Input
    public var onUpdate: ((Update) -> Void)?
    private let follower: ScoreFollower
    private let queue = DispatchQueue(label: "FluteBook.follow")
    private var detector: PitchDetector?
    private let segmenter = NoteSegmenter()
    private var engine: AVAudioEngine?
    private var fileTimer: DispatchSourceTimer?
    private var startHost = 0.0
    private var inputClockOffsetMs = 0.0
    private var lastLevel = 0.0
    private var lastMidi: Int?
    private var lastUpdate = 0.0
    public var sensitivity: Double = 0.5 { didSet { applySensitivity() } }
    /// File input only: samples per delivered buffer (the microphone delivers ~100 ms buffers on macOS).
    public var fileChunk = 1024
    private var samplesConsumed = 0
    private var sampleRate = 48_000.0

    public init(notes: [ScoreNote], input: Input, startIndex: Int? = nil) {
        self.input = input
        follower = ScoreFollower(notes: notes, startIndex: startIndex)
    }

    private func applySensitivity() {
        detector?.silenceRMS = 0.012 - 0.010 * sensitivity
        segmenter.minConfidence = 0.86 - 0.12 * sensitivity
    }

    public static func requestMicrophone(_ done: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: done(true)
        case .notDetermined: AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { done(ok) } }
        default: done(false)
        }
    }

    public func start() throws {
        startHost = CACurrentMediaTime()
        switch input {
        case .microphone:
            if AudioPolicy.isSilent { throw NSError(domain: "FluteBook", code: 7, userInfo: [NSLocalizedDescriptionKey: "Microphone disabled in silent mode"]) }
            let eng = AVAudioEngine()
            let node = eng.inputNode
            let fmt = node.outputFormat(forBus: 0)
            detector = PitchDetector(sampleRate: fmt.sampleRate)
            sampleRate = fmt.sampleRate
            applySensitivity()
            node.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, _ in
                guard let self, let ch = buf.floatChannelData?[0] else { return }
                let samples = Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength)))
                let arrival = self.nowMs()
                self.queue.async { self.consume(samples, arrivalMs: arrival) }
            }
            try eng.start()
            engine = eng
        case .file(let url):
            let file = try AVAudioFile(forReading: url)
            let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: file.processingFormat.sampleRate, channels: 1, interleaved: false)!
            let total = AVAudioFrameCount(file.length)
            guard let all = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: total) else { return }
            try file.read(into: all)
            var mono = [Float](repeating: 0, count: Int(all.frameLength))
            if let ch = all.floatChannelData {
                let n = Int(all.format.channelCount)
                for i in 0..<mono.count { var s: Float = 0; for c in 0..<n { s += ch[c][i] }; mono[i] = s / Float(n) }
            }
            _ = fmt
            detector = PitchDetector(sampleRate: file.processingFormat.sampleRate)
            sampleRate = file.processingFormat.sampleRate
            applySensitivity()
            // feed in real time, in buffers like the microphone's
            let chunk = fileChunk
            var pos = 0
            let interval = Double(chunk) / file.processingFormat.sampleRate
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                guard pos < mono.count else { self.fileTimer?.cancel(); return }
                let end = min(mono.count, pos + chunk)
                self.consume(Array(mono[pos..<end]), arrivalMs: self.nowMs())
                pos = end
            }
            fileTimer = timer
            timer.resume()
        }
    }

    public func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        fileTimer?.cancel()
        fileTimer = nil
    }

    public func jump(to index: Int) {
        queue.async { self.follower.jump(to: index, wallMs: self.nowMs()); self.segmenter.reset() }
    }

    private func nowMs() -> Double { (CACurrentMediaTime() - startHost) * 1000 }

    private func consume(_ samples: [Float], arrivalMs: Double) {
        guard let det = detector else { return }
        samplesConsumed += samples.count
        // The buffer's last sample arrived at `arrivalMs`; place each onset by its position in the audio stream so
        // that several notes inside one large buffer keep their real spacing.
        let endMs = Double(samplesConsumed) / sampleRate * 1000
        for f in det.process(samples) {
            lastLevel = lastLevel * 0.8 + f.rms * 0.2
            if let o = segmenter.process(f) {
                follower.onset(midi: o.midi, wallMs: arrivalMs - max(0, endMs - o.timeMs))
                lastMidi = o.midi
            }
        }
        let t = nowMs()
        if t - lastUpdate > 30 {
            lastUpdate = t
            let u = Update(state: follower.state, level: lastLevel, hearing: lastLevel > (detector?.silenceRMS ?? 0.004) * 1.5, lastMidi: lastMidi)
            let cb = onUpdate
            DispatchQueue.main.async { cb?(u) }
        }
    }

    /// Smoothed cursor position (score ms) for the UI.
    public func cursorScoreMs() -> Double? { queue.sync { follower.cursorScoreMs(wallMs: nowMs()) } }
    public var state: ScoreFollower.State { queue.sync { follower.state } }
}
