import AVFoundation
import Foundation

/// Helpers for writing synthetic audio used by self-tests and the automation driver.
public enum TestAudio {
    public static func writeWAV(_ samples: [Float], sampleRate: Double = 48_000, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples.count))!
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        do {   // scope: AVAudioFile finalises the header when released
            let file = try AVAudioFile(forWriting: url, settings: fmt.settings)
            try file.write(from: buf)
        }
    }
}
