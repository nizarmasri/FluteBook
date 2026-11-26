import Foundation

/// Process-wide audio safety switch. Self-tests and automation lock the process silent at launch:
/// playback then renders offline and the microphone cannot be opened. There is no unlock.
public enum AudioPolicy {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var silent = false
    public static var isSilent: Bool { lock.lock(); defer { lock.unlock() }; return silent }
    public static func lockSilent() { lock.lock(); silent = true; lock.unlock() }
}
