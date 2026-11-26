import AppKit
import SwiftUI

/// Single-key shortcuts for playing hands-free. Handled before menus and the web view, and never while typing.
@MainActor
enum KeyboardShortcuts {
    static let help: [(String, String)] = [
        ("Space", "Play / pause (or start listening in Follow)"),
        ("← →  or pedal", "Previous / next page"),
        ("↑ ↓", "Faster / slower (5%)"),
        ("L", "Switch Play / Follow"),
        ("T", "Transpose"),
        ("F", "Fingering chart"),
        ("R", "Back to the beginning"),
        ("[  ]", "Loop start / end"),
        ("Esc", "Pause, then back to the library"),
        ("⌘F", "Search"), ("⌘D", "Favorite"), ("⌘+  ⌘−", "Bigger / smaller notes"), ("⌘O", "Import a file"),
        ("⌥⌘→  ⌥⌘←", "Next / previous in playlist"), ("⇧⌘N", "New playlist"),
    ]

    static func install(app: AppModel) {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let r = NSApp.keyWindow?.firstResponder, r is NSText || r is NSTextView { return event }   // typing
            let cmd = event.modifierFlags.contains(.command)
            let opt = event.modifierFlags.contains(.option), shift = event.modifierFlags.contains(.shift)
            // playlist shortcuts (handled here so they never depend on menu state)
            if cmd && opt && (event.keyCode == 123 || event.keyCode == 124) {
                return handle(key: event.keyCode == 124 ? "queue-next" : "queue-prev", command: true, app: app) ? nil : event
            }
            if cmd && shift && (event.charactersIgnoringModifiers ?? "").lowercased() == "n" {
                return handle(key: "new-playlist", command: true, app: app) ? nil : event
            }
            if cmd && !["=", "+", "-"].contains(event.charactersIgnoringModifiers ?? "") { return event }
            let key: String
            switch event.keyCode {
            case 49: key = "space"
            case 123: key = "left"
            case 124: key = "right"
            case 125: key = "down"
            case 126: key = "up"
            case 116: key = "pageup"
            case 121: key = "pagedown"
            case 53: key = "escape"
            default: key = (event.charactersIgnoringModifiers ?? "").lowercased()
            }
            return handle(key: key, command: cmd, app: app) ? nil : event
        }
    }

    @discardableResult
    static func handle(key: String, command: Bool, app: AppModel) -> Bool {
        switch key {
        case "queue-next": app.queueStep(1); return true
        case "queue-prev": app.queueStep(-1); return true
        case "new-playlist": app.askNewPlaylist(); return true
        default: break
        }
        if app.upNext != nil {
            // the "Up next" card has the focus: Space starts the next piece now, Esc stays here
            switch key {
            case "space": app.playUpNextNow(); return true
            case "escape": app.cancelUpNext(); return true
            default: break
            }
        }
        if let pdf = app.activePDF {
            switch key {
            case "space": pdf.toggleAuto()
            case "left", "pageup": pdf.turn(-1)
            case "right", "pagedown": pdf.turn(1)
            case "up": pdf.nudgeSpeed(1)
            case "down": pdf.nudgeSpeed(-1)
            case "escape": pdf.stopAuto(); app.back()
            default: return false
            }
            return true
        }
        guard let p = app.activePiece else { return false }
        if command {
            switch key {
            case "=", "+": p.zoom(by: 0.1)
            case "-": p.zoom(by: -0.1)
            default: return false
            }
            return true
        }
        switch key {
        case "space": p.togglePlay()
        case "left", "pageup": p.turnPage(-1)
        case "right", "pagedown": p.turnPage(1)
        case "up": p.nudgeTempo(1)
        case "down": p.nudgeTempo(-1)
        case "l": p.setMode(p.mode == .play ? .follow : .play)
        case "t": p.showTransposePopover.toggle()
        case "f": p.showFingering.toggle()
        case "r": p.restartFromBeginning()
        case "[": p.setLoopStart()
        case "]": p.setLoopEnd()
        case "escape":
            if p.isPlaying || p.isFollowing { p.pause() } else { app.back() }
        default: return false
        }
        return true
    }
}

struct ShortcutsSheet: View {
    var dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Keyboard shortcuts").font(DS.title(20))
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                ForEach(KeyboardShortcuts.help, id: \.0) { k, v in
                    GridRow {
                        Text(k).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(DS.ink)
                        Text(v).font(DS.body).foregroundStyle(DS.muted)
                    }
                }
            }
            Text("Bluetooth page-turn pedals work automatically (they send arrow or Page keys).").font(DS.caption).foregroundStyle(DS.muted)
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 440)
    }
}
