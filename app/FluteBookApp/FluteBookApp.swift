import AppKit
import FluteEngine
import SwiftUI
import UniformTypeIdentifiers

@main
struct FluteBookApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            SettingsView().environment(delegate.model)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import…") { delegate.model.presentImport() }.keyboardShortcut("o")
            }
            CommandGroup(after: .textEditing) {
                Button("Search") {
                    delegate.model.path = []
                    delegate.model.sidebar = .home
                    delegate.model.focusSearchToken += 1
                }.keyboardShortcut("f")
            }
            CommandMenu("Playback") {
                let p = delegate.model.activePiece
                Button("Play / Pause") { p?.togglePlay() }.disabled(p == nil)
                Button("Back to the Beginning") { p?.restartFromBeginning() }.disabled(p == nil)
                Divider()
                Button("Faster") { p?.nudgeTempo(1) }.disabled(p == nil)
                Button("Slower") { p?.nudgeTempo(-1) }.disabled(p == nil)
                Divider()
                Button("Next Page") { p?.turnPage(1) }.disabled(p == nil)
                Button("Previous Page") { p?.turnPage(-1) }.disabled(p == nil)
                Divider()
                Button("Bigger Notes") { p?.zoom(by: 0.1) }.keyboardShortcut("+").disabled(p == nil)
                Button("Smaller Notes") { p?.zoom(by: -0.1) }.keyboardShortcut("-").disabled(p == nil)
                Divider()
                Button("Add to Favorites") { if let p { delegate.model.toggleFavorite(p.work) } }.keyboardShortcut("d").disabled(p == nil)
                Divider()
                // always enabled (menu state may not refresh); both are no-ops outside a playlist
                Button("Next in Playlist") { delegate.model.queueStep(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Button("Previous in Playlist") { delegate.model.queueStep(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            }
            CommandGroup(after: .newItem) {
                Button("New Playlist…") { delegate.model.askNewPlaylist() }.keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .help) {
                Button("Keyboard Shortcuts") { delegate.showShortcuts() }.keyboardShortcut("/")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let options: LaunchOptions
    let model: AppModel
    private(set) var window: NSWindow?
    private var automation: AutomationDriver?

    override init() {
        let o = LaunchOptions.current
        o.applyProcessGuards()          // silent lock + crash guard before anything else exists
        options = o
        model = AppModel(options: o)
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if options.isAutomation && !options.regularUI { NSApp.setActivationPolicy(.accessory) }   // never in the Dock, never activated
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppSettings.apply(model.settings.appearance)
        let screen: NSScreen?
        if options.isAutomation {
            screen = Screens.builtIn()
            if screen == nil {
                try? FileManager.default.createDirectory(at: options.automationDir!, withIntermediateDirectories: true)
                try? #"{"ok": false, "error": "no built-in display online"}"#.write(to: options.automationDir!.appendingPathComponent("ready.json"), atomically: true, encoding: .utf8)
                exit(3)
            }
        } else {
            screen = NSScreen.main
        }
        let vf = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = options.windowSize ?? CGSize(width: min(1320, vf.width - 80), height: min(860, vf.height - 60))
        let frame = CGRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2, width: size.width, height: size.height).integral

        let root = RootView()
            .environment(model)
            .frame(minWidth: 760, minHeight: 520)
            .onDrop(of: [.fileURL], isTargeted: nil) { [model] providers in
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        if let url { Task { @MainActor in model.importFiles([url]) } }
                    }
                }
                return true
            }
        let host = NSHostingController(rootView: root)
        host.sceneBridgingOptions = [.toolbars, .title]
        let w = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: true)
        w.contentViewController = host
        w.toolbarStyle = .unified
        w.isRestorable = false
        w.isReleasedWhenClosed = false
        w.title = "FluteBook"
        w.setFrame(frame, display: false)      // the hosting controller may have resized it
        window = w
        KeyboardShortcuts.install(app: model)

        if let dir = options.automationDir {
            let d = AutomationDriver(dir: dir, app: model)
            d.window = w
            automation = d
            w.orderFrontRegardless()            // visible on the built-in screen, but not key and not active
            d.start()
        } else {
            w.setFrameAutosaveName("FluteBookMain")
            w.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func showShortcuts() {
        guard let w = window else { return }
        var sheetWindow: NSWindow?
        let view = ShortcutsSheet { if let s = sheetWindow { w.endSheet(s) } }
        sheetWindow = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.beginSheet(sheetWindow!)
    }
}
