import AppKit
import FluteEngine
import SwiftUI

/// File-based command channel for silent, non-intrusive self-testing.
/// A client writes `<dir>/cmd-<n>.json` ({"id": n, "action": "...", ...}); the app executes it on the main actor,
/// exactly as the UI would, and writes `<dir>/res-<n>.json` with the outcome and a state snapshot.
/// Screenshots are taken by the client with `screencapture -o -x -l <windowNumber>`, so nothing is ever activated.
@MainActor
final class AutomationDriver {
    let dir: URL
    unowned let app: AppModel
    weak var window: NSWindow?
    private var timer: Timer?
    private var busy = false

    init(dir: URL, app: AppModel) {
        self.dir = dir
        self.app = app
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func start() {
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        write(name: "ready.json", ["ok": true, "state": state()])
    }

    private func poll() {
        guard !busy else { return }
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix("cmd-") && $0.hasSuffix(".json") }.sorted()
        guard let f = files.first else { return }
        let url = dir.appendingPathComponent(f)
        guard let data = try? Data(contentsOf: url), let cmd = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        try? FileManager.default.removeItem(at: url)
        busy = true
        let id = cmd["id"] as? Int ?? 0
        Task { @MainActor in
            var res: [String: Any] = ["id": id]
            do {
                if let extra = try await self.execute(cmd) { res["result"] = extra }
                res["ok"] = true
            } catch {
                res["ok"] = false
                res["error"] = "\(error)"
            }
            res["state"] = self.state()
            self.write(name: "res-\(id).json", res)
            self.busy = false
        }
    }

    struct Failure: Error, CustomStringConvertible { let description: String }

    private func execute(_ c: [String: Any]) async throws -> Any? {
        let action = c["action"] as? String ?? ""
        func num(_ k: String) -> Double? { (c[k] as? NSNumber)?.doubleValue }
        func str(_ k: String) -> String? { c[k] as? String }
        func piece() throws -> PieceModel { guard let p = app.activePiece else { throw Failure(description: "no piece open") }; return p }

        switch action {
        case "state": return nil
        case "search":
            app.sidebar = .home
            app.path = []
            app.searchNow(str("query") ?? "")
            return app.results.prefix(20).map { ["title": $0.title, "composer": $0.composer, "kind": $0.kind.rawValue, "id": $0.id] }
        case "type":   // goes through the debounced UI path
            app.query = str("query") ?? ""
            try await Task.sleep(for: .milliseconds(400))
        case "filters":
            if let v = c["interactiveOnly"] as? Bool { app.filters.interactiveOnly = v }
            if c.keys.contains("category") { app.filters.category = str("category") }
            try await Task.sleep(for: .milliseconds(300))
        case "sidebar":
            let item = str("item") ?? "home"
            app.path = []
            if item.hasPrefix("category:") { app.sidebar = .category(String(item.dropFirst(9))) }
            else { app.sidebar = item == "favorites" ? .favorites : item == "mymusic" ? .myMusic : .home }
        case "openResult":
            let i = Int(num("index") ?? 0)
            guard i < app.results.count else { throw Failure(description: "no result \(i)") }
            app.open(app.results[i])
            try await waitForPiece()
        case "openWork":
            guard let lib = app.library, let w = lib.work(Int(num("work") ?? 0)) else { throw Failure(description: "no work") }
            app.open(w)
            try await waitForPiece()
        case "openUserPiece":
            app.path.append(.userPiece(Int(num("piece") ?? 0)))
            try await waitForPiece()
        case "back": app.back()
        case "play": try piece().play()
        case "pause": try piece().pause()
        case "togglePlay": try piece().togglePlay()
        case "restart": try piece().restartFromBeginning()
        case "tempo":
            let p = try piece()
            if let f = num("factor") { p.setTempo(f) } else { p.nudgeTempo(Int(num("steps") ?? 1)) }
        case "transpose": let p = try piece(); p.setTranspose(Int(num("semitones") ?? 0)); try await waitForLayout(p)
        case "mode": try piece().setMode(str("mode") == "follow" ? .follow : .play)
        case "page": try piece().turnPage(Int(num("delta") ?? 1))
        case "fingering": let p = try piece(); p.showFingering = (c["on"] as? Bool) ?? !p.showFingering
        case "view": let p = try piece(); p.setViewMode(str("mode") ?? "spread"); try await waitForLayout(p)
        case "zoom": let p = try piece(); p.zoom(by: num("delta") ?? 0.1); try await waitForLayout(p)
        case "favorite": let p = try piece(); app.toggleFavorite(p.work)
        case "tapNote": try piece().tapNote(index: Int(num("index") ?? 0))
        case "loopStart": try piece().setLoopStart()
        case "loopEnd": try piece().setLoopEnd()
        case "loopClear": try piece().clearLoop()
        case "version":
            let p = try piece()
            let i = Int(num("index") ?? 0)
            guard i < p.versions.count else { throw Failure(description: "no version \(i)") }
            p.selectVersion(p.versions[i])
            try await waitForPiece()
        case "accompaniment": try piece().setAccompaniment(c["on"] as? Bool ?? true)
        case "metronome": try piece().setMetronome(c["on"] as? Bool ?? true)
        case "settings":
            if let v = num("getReadySeconds") { app.settings.getReadySeconds = v }
            if let v = num("countInBars") { app.settings.countInBars = Int(v) }
            if let v = str("appearance") { app.settings.appearance = v }
            if let v = c["latinNotes"] as? Bool { app.settings.latinNoteNames = v }
        case "windowSize":
            guard let w = window, let s = w.screen else { throw Failure(description: "no window") }
            let size = CGSize(width: num("width") ?? 1280, height: num("height") ?? 800)
            let vf = s.visibleFrame
            let frame = CGRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2, width: min(size.width, vf.width), height: min(size.height, vf.height))
            w.setFrame(frame, display: true)
            try await Task.sleep(for: .milliseconds(500))
            if let p = app.activePiece { try await waitForLayout(p) }
        case "key":   // simulate a keyboard shortcut through the same handler real keys use
            guard let k = str("key") else { throw Failure(description: "key?") }
            _ = KeyboardShortcuts.handle(key: k, command: c["command"] as? Bool ?? false, app: app)
        case "js":
            guard let p = app.activePiece else { throw Failure(description: "no piece") }
            return await p.bridge.evaluate(str("code") ?? "0")
        case "openPDFs":
            return app.user.allPDFs().map { ["id": $0.id, "title": $0.title, "path": $0.path] }
        case "openPDF":
            guard let p = app.user.allPDFs().first(where: { $0.id == Int(num("pdf") ?? 0) }) else { throw Failure(description: "no pdf") }
            app.openPDF(p)
            try await Task.sleep(for: .milliseconds(600))
        case "pdfTurn": app.activePDF?.turn(Int(num("delta") ?? 1))
        case "pdfAdvance": app.activePDF?.advance()
        case "import":
            app.importFiles([URL(fileURLWithPath: str("path") ?? "")])
            try await waitForConversion()
        case "convertPDF":
            guard let p = app.user.allPDFs().first(where: { $0.id == Int(num("pdf") ?? 0) }) else { throw Failure(description: "no pdf") }
            app.convertPDF(p)
            try await waitForConversion(timeout: 900)
        case "addPDF":
            let path = str("path") ?? ""
            let key = str("key") ?? "file:test"
            return app.user.addPDF(key: key, fileName: URL(fileURLWithPath: path).lastPathComponent, path: path, title: str("title") ?? "")
        case "imslpBrowse":
            guard let lib = app.library, let w = lib.work(Int(num("work") ?? 0)) else { throw Failure(description: "no work") }
            app.path = [.imslp(w.id)]
            try await Task.sleep(for: .milliseconds(500))
            if let s = str("url"), !s.isEmpty, let url = URL(string: s) {
                app.browserOverride = url
                try await Task.sleep(for: .milliseconds(1500))
            }
        case "playToSearch":
            app.path = []; app.sidebar = .home
            app.startListening()
            let deadline = Date().addingTimeInterval(num("seconds") ?? 15)
            while app.listening && Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
            app.stopListening()
            let t0 = Date()
            while (!app.melodyIndexReady || app.melodySearchRunning) && Date().timeIntervalSince(t0) < 15 { try await Task.sleep(for: .milliseconds(100)) }
            try await Task.sleep(for: .milliseconds(300))
            return ["searchSeconds": Date().timeIntervalSince(t0), "heard": app.heardNotes, "results": app.melodyResults.prefix(5).map { "\($0.title) | \($0.composer)" }]
        case "closeMelody": app.closeMelodyPanel()
        // playlists
        case "createPlaylist":
            let w = (c["addCurrent"] as? Bool == true) ? app.activePiece?.work : nil
            return ["playlist": app.createPlaylist(named: str("name") ?? "", adding: w)]
        case "addToPlaylist":
            let id = Int(num("playlist") ?? 0)
            if let i = num("result").map(Int.init) {
                guard i < app.results.count else { throw Failure(description: "no result \(i)") }
                app.add(app.results[i], toPlaylist: id)
            } else { app.add(try piece().work, toPlaylist: id) }
        case "openPlaylist":
            app.path = []
            app.sidebar = .playlist(Int(num("playlist") ?? 0))
            try await Task.sleep(for: .milliseconds(400))
            return app.playlistWorks(Int(num("playlist") ?? 0)).map { "\($0.work.title) | \($0.work.composer)" }
        case "playPlaylist":
            let m = str("mode") ?? "play"
            app.playPlaylist(Int(num("playlist") ?? 0), from: Int(num("index") ?? 0), mode: m == "none" ? nil : (m == "follow" ? .follow : .play))
            try await waitForPiece()
        case "movePlaylistItem":
            let from = Int(num("from") ?? 0), to = Int(num("to") ?? 0)
            app.movePlaylist(Int(num("playlist") ?? 0), from: IndexSet(integer: from), to: to)
        case "removePlaylistItem":
            let id = Int(num("playlist") ?? 0)
            let e = app.playlistWorks(id)
            let i = Int(num("index") ?? 0)
            guard i < e.count else { throw Failure(description: "no item \(i)") }
            app.removeFromPlaylist(id, entry: e[i].entry.id)
        case "playlistPrompt":   // show the real alert (create | rename | delete); "confirm" with text submits it
            let id = Int(num("playlist") ?? 0)
            switch str("kind") ?? "create" {
            case "rename": app.askRenamePlaylist(id)
            case "delete": app.askDeletePlaylist(id)
            case "confirm":
                if let t = str("text") { app.playlistPromptText = t }
                app.confirmPlaylistPrompt()
            case "cancel": app.playlistPrompt = nil
            default: app.askNewPlaylist(adding: (c["addCurrent"] as? Bool == true) ? app.activePiece?.work : nil)
            }
            try await Task.sleep(for: .milliseconds(500))
        case "queueStep":
            app.queueStep(Int(num("delta") ?? 1))
            try await waitForPiece()
        case "upNextNow": app.playUpNextNow(); try await waitForPiece()
        case "cancelUpNext": app.cancelUpNext()
        case "closeBrowser":
            app.browserDismissToken += 1
            try await Task.sleep(for: .milliseconds(500))
        case "browserJS":
            guard let b = app.activeBrowser else { throw Failure(description: "no browser") }
            let r = try? await b.web.evaluateJavaScript(str("code") ?? "0")
            try await Task.sleep(for: .milliseconds(Int(num("waitMs") ?? 1500)))
            return r.map { "\($0)" }
        case "browserState":
            guard let b = app.activeBrowser else { throw Failure(description: "no browser") }
            return ["title": b.title, "status": b.status, "url": b.web.url?.absoluteString ?? ""]
        case "settingsSheet":
            app.showSettingsSheet = (c["on"] as? Bool) ?? true
            try await Task.sleep(for: .milliseconds(600))
        case "clearSearch": app.query = ""; try await Task.sleep(for: .milliseconds(200))
        case "log": return app.automationLines
        case "notes":
            let p = try piece()
            return p.notes.map { [$0.midi, $0.onMs, $0.offMs, $0.id, p.page(of: $0.id)] as [Any] }
        case "quit":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { exit(0) }   // never leave a test instance behind
        default: throw Failure(description: "unknown action \(action)")
        }
        return nil
    }

    private func waitForPiece(timeout: Double = 20) async throws {
        let start = Date()
        try await Task.sleep(for: .milliseconds(200))
        while Date().timeIntervalSince(start) < timeout {
            if let p = app.activePiece {
                if case .failed(let m) = p.state { throw Failure(description: "load failed: \(m)") }
                if p.state == .ready && p.pageCount > 0 { try await Task.sleep(for: .milliseconds(350)); return }
            } else if !app.path.isEmpty, case .imslp = app.path.last! { try await Task.sleep(for: .milliseconds(300)); return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(description: "timeout waiting for piece")
    }

    private func waitForLayout(_ p: PieceModel) async throws {
        try await Task.sleep(for: .milliseconds(250))
        let start = Date()
        while Date().timeIntervalSince(start) < 10 {
            if p.state == .ready && p.pageCount > 0 { try await Task.sleep(for: .milliseconds(300)); return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func waitForConversion(timeout: Double = 120) async throws {
        try await Task.sleep(for: .milliseconds(200))
        let start = Date()
        while app.conversion != nil && Date().timeIntervalSince(start) < timeout { try await Task.sleep(for: .milliseconds(200)) }
        try await Task.sleep(for: .milliseconds(400))
    }

    func state() -> [String: Any] {
        var s: [String: Any] = [
            "windowNumber": window?.windowNumber ?? 0,
            "sheetWindowNumber": window?.attachedSheet?.windowNumber ?? 0,
            "windowFrame": window.map { [$0.frame.origin.x, $0.frame.origin.y, $0.frame.width, $0.frame.height] } ?? [],
            "screenBuiltIn": window?.screen.map { s in
                (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDisplayIsBuiltin($0.uint32Value) != 0 }
            } ?? false,
            "isKeyWindow": window?.isKeyWindow ?? false, "appActive": NSApp.isActive,
            "silent": AudioPolicy.isSilent, "query": app.query,
            "activationPolicy": NSApp.activationPolicy().rawValue,
            "menus": NSApp.mainMenu?.items.map(\.title) ?? [],
            "playbackMenu": NSApp.mainMenu?.items.first(where: { $0.title == "Playback" })?.submenu?.items.map(\.title) ?? [], "resultCount": app.results.count,
            "routes": app.path.map { "\($0)" }, "sidebar": "\(String(describing: app.sidebar))", "toast": app.toast ?? "",
            "favorites": app.favoriteKeys.count, "recents": app.recentKeys.count, "conversion": app.conversion ?? "",
            "latinNotes": app.settings.latinNoteNames, "settingsSheet": app.showSettingsSheet,
            "playlists": app.playlists.map { ["id": $0.id, "name": $0.name, "count": $0.count] },
            "queue": app.queue.map { ["playlist": $0.playlistID, "name": $0.name, "index": $0.index, "count": $0.works.count, "active": app.queueIsActive] as [String: Any] } ?? [:],
            "upNext": app.upNext.map { ["title": $0.work.title, "remaining": $0.remaining] as [String: Any] } ?? [:],
            "prompt": app.playlistPrompt.map { "\($0)" } ?? "",
            "path": app.path.map { "\($0)" },
        ]
        if let p = app.activePiece { s["piece"] = p.snapshot }
        if let r = app.activePDF { s["pdf"] = ["slots": r.slots.map { $0 ?? -1 }, "current": r.current, "pages": r.pageCount, "auto": r.autoAdvance] }
        return s
    }

    private func write(name: String, _ obj: [String: Any]) {
        let tmp = dir.appendingPathComponent(".\(name).tmp")
        guard let d = try? JSONSerialization.data(withJSONObject: sanitize(obj), options: [.prettyPrinted, .sortedKeys]) else { return }
        try? d.write(to: tmp)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        try? FileManager.default.moveItem(at: tmp, to: dir.appendingPathComponent(name))
    }

    private func sanitize(_ v: Any) -> Any {
        switch v {
        case let d as [String: Any]: return d.mapValues { sanitize($0) }
        case let a as [Any]: return a.map { sanitize($0) }
        case let n as Double: return n.isFinite ? n : 0
        case is String, is Int, is Bool, is NSNumber, is NSNull: return v
        default: return "\(v)"
        }
    }
}
