import AppKit
import FluteEngine

/// Launch-time decisions. Automation and self-test launches are locked silent before anything else runs.
struct LaunchOptions {
    var automationDir: URL?
    var silent = false
    var audioInputFile: URL?
    var libraryURL: URL?
    var dataDir: URL?
    var windowSize: CGSize?
    var regularUI = false      // automation, but with the normal app UI (Dock icon, menu bar, Settings scene)

    var isAutomation: Bool { automationDir != nil }

    static let current = LaunchOptions(arguments: CommandLine.arguments)

    init(arguments: [String]) {
        var it = arguments.dropFirst().makeIterator()
        while let a = it.next() {
            switch a {
            case "--automation": automationDir = it.next().map { URL(fileURLWithPath: $0) }
            case "--silent": silent = true
            case "--regular-ui": regularUI = true
            case "--audio-input-file": audioInputFile = it.next().map { URL(fileURLWithPath: $0) }
            case "--library": libraryURL = it.next().map { URL(fileURLWithPath: $0) }
            case "--data-dir": dataDir = it.next().map { URL(fileURLWithPath: $0) }
            case "--window-size":
                if let v = it.next() {
                    let p = v.split(separator: "x").compactMap { Double($0) }
                    if p.count == 2 { windowSize = CGSize(width: p[0], height: p[1]) }
                }
            default: break
            }
        }
        if automationDir != nil { silent = true }
        if automationDir != nil && dataDir == nil { dataDir = automationDir!.appendingPathComponent("userdata") }
    }

    /// Must run first thing in main().
    func applyProcessGuards() {
        if silent { AudioPolicy.lockSilent() }
        if isAutomation { CrashGuard.install() }
    }
}

/// In test runs a crash must never produce a "quit unexpectedly" dialog on the user's screen: fatal signals
/// (including Swift traps, which arrive as SIGTRAP on arm64) exit immediately, before a crash report is written.
enum CrashGuard {
    static func install() {
        for sig in [SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGTRAP, SIGSYS] {
            signal(sig) { s in _exit(128 + s) }
        }
    }
}

enum Screens {
    /// The laptop's own display (never the external monitor the user works on).
    static func builtIn() -> NSScreen? {
        NSScreen.screens.first { s in
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(n.uint32Value) != 0
        }
    }
}
