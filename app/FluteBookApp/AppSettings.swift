import AppKit
import FluteCore
import Foundation
import Observation

/// App-wide preferences. Automation runs use their own defaults suite so tests never touch the user's settings.
@MainActor @Observable
final class AppSettings {
    private let defaults: UserDefaults

    var getReadySeconds: Double { didSet { defaults.set(getReadySeconds, forKey: "getReadySeconds") } }
    var countInBars: Int { didSet { defaults.set(countInBars, forKey: "countInBars") } }
    var followSensitivity: Double { didSet { defaults.set(followSensitivity, forKey: "followSensitivity") } }
    var appearance: String { didSet { defaults.set(appearance, forKey: "appearance"); Self.apply(appearance) } }
    var defaultView: String { didSet { defaults.set(defaultView, forKey: "defaultView") } }
    var builderPath: String { didSet { defaults.set(builderPath, forKey: "builderPath") } }
    var latinNoteNames: Bool { didSet { defaults.set(latinNoteNames, forKey: "latinNoteNames") } }
    var noteNaming: NoteNaming { latinNoteNames ? .latin : .letters }

    init(automation: Bool) {
        let d = automation ? (UserDefaults(suiteName: "com.nizarmasri.FluteBook.automation") ?? .standard) : .standard
        if automation { d.removePersistentDomain(forName: "com.nizarmasri.FluteBook.automation") }
        defaults = d
        getReadySeconds = d.object(forKey: "getReadySeconds") as? Double ?? 3
        countInBars = d.object(forKey: "countInBars") as? Int ?? 1
        followSensitivity = d.object(forKey: "followSensitivity") as? Double ?? 0.5
        appearance = d.string(forKey: "appearance") ?? "system"
        defaultView = d.string(forKey: "defaultView") ?? "spread"
        builderPath = d.string(forKey: "builderPath") ?? (NSHomeDirectory() + "/Projects/FluteBook/builder")
        latinNoteNames = d.object(forKey: "latinNoteNames") as? Bool ?? false
        Self.apply(appearance)
    }

    static func apply(_ appearance: String) {
        switch appearance {
        case "light": NSApp?.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp?.appearance = NSAppearance(named: .darkAqua)
        default: NSApp?.appearance = nil
        }
    }
}

import AppKit
