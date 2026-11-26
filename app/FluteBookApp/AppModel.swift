import AppKit
import FluteCore
import FluteEngine
import Observation
import SwiftUI

enum SidebarItem: Hashable {
    case home, favorites, myMusic
    case category(String)
    case playlist(Int)
}

/// Pieces opened from a playlist play through in order.
struct PlayQueue: Equatable {
    let playlistID: Int
    var name: String
    var works: [WorkSummary]
    var index: Int
    var current: WorkSummary { works[index] }
    var next: WorkSummary? { index + 1 < works.count ? works[index + 1] : nil }
}

struct UpNext: Equatable {
    var work: WorkSummary
    var remaining: Int
}

enum PlaylistPrompt: Equatable {
    case create(adding: WorkSummary?)
    case rename(Int)
    case delete(Int)
}

enum Route: Hashable {
    case piece(Int)          // library work id (interactive)
    case userPiece(Int)      // imported / converted piece id
    case imslp(Int)          // library work id (pdf / pdf_other)
    case pdf(Int)            // downloaded PDF id
}

@MainActor @Observable
final class AppModel {
    let options: LaunchOptions
    let settings: AppSettings
    private(set) var library: LibraryStore?
    private(set) var libraryError: String?
    let user: UserStore

    var sidebar: SidebarItem? = .home { didSet { if oldValue != sidebar { path = [] } } }
    var path: [Route] = [] {
        // leaving the playlist's piece (back button, sidebar, anything) cancels a pending "Up next"
        didSet { if upNext != nil && !queueIsActive { cancelUpNext() } }
    }
    var query = "" { didSet { if query != oldValue { scheduleSearch() } } }
    var filters = SearchFilters() { didSet { if filters != oldValue { scheduleSearch() } } }
    private(set) var results: [WorkSummary] = []
    private(set) var searching = false
    private(set) var searchedQuery = ""
    var focusSearchToken = 0
    var toast: String?

    private(set) var favoriteKeys: [String] = []
    private(set) var favoriteWorkIDs: Set<Int> = []
    private(set) var recentKeys: [String] = []
    private(set) var categories: [CategoryInfo] = []

    // playlists
    private(set) var playlists: [Playlist] = []
    private(set) var playlistRevision = 0
    private(set) var queue: PlayQueue?
    private(set) var upNext: UpNext?
    var playlistPrompt: PlaylistPrompt?
    var playlistPromptText = ""
    @ObservationIgnored private var upNextTask: Task<Void, Never>?
    /// The next piece to open should start by itself (playlist play-through).
    @ObservationIgnored var pendingAutoplay: (route: Route, mode: PieceModel.Mode)?
    static let upNextSeconds = 5

    /// The piece on screen (for menus, shortcuts and automation).
    var activePiece: PieceModel?
    var activePDF: PDFReaderModel?

    private var searchTask: Task<Void, Never>?
    private var pieceCache: [Route: PieceModel] = [:]
    private var playbackEngine: PlaybackEngine?

    init(options: LaunchOptions) {
        self.options = options
        settings = AppSettings(automation: options.isAutomation)
        let folder = options.dataDir ?? UserStore.defaultFolder
        user = try! UserStore(folder: folder)
        let url = options.libraryURL ?? LibraryStore.defaultURL
        do {
            library = try LibraryStore(url: url)
            categories = library!.categories()
        } catch {
            libraryError = "The music library wasn't found at \(url.path). Build it with builder/scripts/build-library.sh."
        }
        refreshUserLists()
    }

    var totalWorks: Int { library?.totalWorks ?? 0 }

    // MARK: user lists

    func refreshUserLists() {
        playlists = user.playlists()
        playlistRevision += 1
        favoriteKeys = user.favorites()
        recentKeys = user.recents(limit: 24)
        favoriteWorkIDs = Set(works(forKeys: favoriteKeys).map(\.id))
    }

    /// Resolve stable keys to current works (imports included), without duplicates.
    func works(forKeys keys: [String]) -> [WorkSummary] {
        var seen = Set<Int>()
        return keys.compactMap { key -> WorkSummary? in
            if key.hasPrefix("user:"), let id = Int(key.dropFirst(5)), let p = user.piece(id) {
                return WorkSummary(id: -id, title: p.piece.title, composer: p.piece.composer, category: "My Music", kind: .imported,
                                   difficulty: nil, key: "", seconds: nil, versions: 1, hasAccompaniment: p.accompaniment != nil,
                                   lineOrigin: p.piece.origin, imslpID: nil)
            }
            return library?.resolve(key)
        }.filter { seen.insert($0.id).inserted }
    }

    func stableKey(_ w: WorkSummary) -> String { library?.stableKey(w) ?? "user:\(-w.id)" }

    func isFavorite(_ w: WorkSummary) -> Bool { favoriteWorkIDs.contains(w.id) }

    func toggleFavorite(_ w: WorkSummary) {
        let on = !isFavorite(w)
        if on {
            user.setFavorite(stableKey(w), true)
        } else {
            // remove whichever stored key(s) point at this work
            for k in favoriteKeys where works(forKeys: [k]).first?.id == w.id { user.setFavorite(k, false) }
        }
        refreshUserLists()
        showToast(on ? "Added to Favorites" : "Removed from Favorites")
    }

    // MARK: playlists

    func playlistName(_ id: Int) -> String { playlists.first { $0.id == id }?.name ?? "Playlist" }

    /// The playlist's pieces in order (entries whose piece no longer exists are skipped).
    func playlistWorks(_ id: Int) -> [(entry: PlaylistEntry, work: WorkSummary)] {
        user.playlistEntries(id).compactMap { e in works(forKeys: [e.key]).first.map { (entry: e, work: $0) } }
    }

    private func suggestedPlaylistName() -> String {
        let names = Set(playlists.map { $0.name.lowercased() })
        var n = playlists.count + 1
        while names.contains("playlist \(n)") { n += 1 }
        return "Playlist \(n)"
    }

    func askNewPlaylist(adding w: WorkSummary? = nil) {
        playlistPromptText = suggestedPlaylistName()
        playlistPrompt = .create(adding: w)
    }
    func askRenamePlaylist(_ id: Int) { playlistPromptText = playlistName(id); playlistPrompt = .rename(id) }
    func askDeletePlaylist(_ id: Int) { playlistPrompt = .delete(id) }

    func confirmPlaylistPrompt() {
        guard let p = playlistPrompt else { return }
        playlistPrompt = nil
        let name = playlistPromptText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch p {
        case .create(let w):
            let id = createPlaylist(named: name, adding: w)
            if w == nil { sidebar = .playlist(id) }
        case .rename(let id):
            guard !name.isEmpty else { return }
            user.renamePlaylist(id, to: name)
            if queue?.playlistID == id { queue?.name = name }
            refreshUserLists()
        case .delete(let id):
            deletePlaylist(id)
        }
    }

    @discardableResult
    func createPlaylist(named name: String, adding w: WorkSummary? = nil) -> Int {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? suggestedPlaylistName() : name
        let id = user.createPlaylist(name: n)
        if let w { user.addToPlaylist(id, key: stableKey(w)) }
        refreshUserLists()
        showToast(w == nil ? "Created “\(n)”" : "Added to “\(n)”")
        return id
    }

    func add(_ w: WorkSummary, toPlaylist id: Int) {
        let name = playlistName(id)
        if playlistWorks(id).contains(where: { $0.work.id == w.id }) { showToast("Already in “\(name)”"); return }
        user.addToPlaylist(id, key: stableKey(w))
        refreshUserLists()
        if queue?.playlistID == id { queue?.works.append(w) }
        showToast("Added to “\(name)”")
    }

    func removeFromPlaylist(_ id: Int, entry: Int) {
        let removed = playlistWorks(id).first { $0.entry.id == entry }?.work
        user.removePlaylistEntry(entry)
        refreshUserLists()
        if let removed, var q = queue, q.playlistID == id, let i = q.works.firstIndex(of: removed), i != q.index {
            q.works.remove(at: i)
            if i < q.index { q.index -= 1 }
            queue = q
        }
    }

    func movePlaylist(_ id: Int, from: IndexSet, to: Int) {
        let visible = playlistWorks(id)
        var ids = visible.map(\.entry.id)
        ids.move(fromOffsets: from, toOffset: to)
        let hidden = user.playlistEntries(id).map(\.id).filter { !ids.contains($0) }
        user.reorderPlaylist(id, entryIDs: ids + hidden)
        refreshUserLists()
        if var q = queue, q.playlistID == id {
            let cur = q.current
            q.works = playlistWorks(id).map(\.work)
            q.index = q.works.firstIndex(of: cur) ?? 0
            queue = q
        }
    }

    func deletePlaylist(_ id: Int) {
        let name = playlistName(id)
        user.deletePlaylist(id)
        if sidebar == .playlist(id) { sidebar = .home }
        if queue?.playlistID == id { queue = nil; cancelUpNext() }
        refreshUserLists()
        showToast("Deleted “\(name)”")
    }

    // MARK: play-through

    func route(for w: WorkSummary) -> Route {
        switch w.kind {
        case .interactive: return .piece(w.id)
        case .imported: return .userPiece(-w.id)
        case .pdf, .pdfOther: return .imslp(w.id)
        }
    }

    /// The piece on screen is the playlist's current piece.
    var queueIsActive: Bool {
        guard let q = queue, let last = path.last else { return false }
        return route(for: q.current) == last
    }

    func playPlaylist(_ id: Int, from index: Int = 0, mode: PieceModel.Mode? = .play) {
        let items = playlistWorks(id).map(\.work)
        guard index < items.count else { return }
        cancelUpNext()
        queue = PlayQueue(playlistID: id, name: playlistName(id), works: items, index: index)
        openQueued(index, autoplay: mode, replace: false)
    }

    private func openQueued(_ i: Int, autoplay: PieceModel.Mode?, replace: Bool) {
        guard var q = queue, i >= 0, i < q.works.count else { return }
        q.index = i
        queue = q
        let w = q.works[i]
        let r = route(for: w)
        pendingAutoplay = (autoplay != nil && (w.kind == .interactive || w.kind == .imported)) ? (r, autoplay!) : nil
        user.touch(stableKey(w))
        refreshUserLists()
        if replace, !path.isEmpty { path[path.count - 1] = r } else { path.append(r) }
    }

    func queueStep(_ delta: Int) {
        guard let q = queue, q.index + delta >= 0, q.index + delta < q.works.count else { return }
        let keepPlaying = activePiece.map { $0.isPlaying || $0.isFollowing } ?? false
        let mode = activePiece?.mode ?? .play
        cancelUpNext()
        activePiece?.stopAll()
        openQueued(q.index + delta, autoplay: keepPlaying ? mode : nil, replace: true)
    }

    /// Called when a piece plays (or is followed) to its end.
    func pieceFinished(_ m: PieceModel) {
        guard activePiece === m, queueIsActive, let q = queue else { return }
        // auto-advance goes to the next piece that can play by itself (PDF-only entries are skipped; ⏭ still visits them)
        guard let nextIndex = q.works.indices.first(where: { $0 > q.index && [.interactive, .imported].contains(q.works[$0].kind) }) else {
            showToast("End of “\(q.name)”"); return
        }
        let next = q.works[nextIndex]
        let mode = m.mode
        cancelUpNext()
        upNext = UpNext(work: next, remaining: Self.upNextSeconds)
        upNextTask = Task { @MainActor [weak self] in
            for s in stride(from: Self.upNextSeconds, to: 0, by: -1) {
                self?.upNext?.remaining = s
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            guard let self, self.upNext != nil, self.queueIsActive, self.activePiece === m else { self?.cancelUpNext(); return }
            self.upNext = nil
            self.openQueued(nextIndex, autoplay: mode, replace: true)
        }
    }

    func playUpNextNow() {
        guard let u = upNext, let q = queue, let i = q.works.firstIndex(of: u.work) else { return }
        let mode = activePiece?.mode ?? .play
        cancelUpNext()
        openQueued(i, autoplay: mode, replace: true)
    }

    func cancelUpNext() {
        upNextTask?.cancel()
        upNextTask = nil
        upNext = nil
    }

    func showToast(_ s: String) {
        toast = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if self.toast == s { self.toast = nil }
        }
    }

    // MARK: search

    private func scheduleSearch() {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let lib = library else { results = []; searchedQuery = ""; searching = false; return }
        let f = filters
        searching = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            if Task.isCancelled { return }
            let r = await Task.detached(priority: .userInitiated) { lib.search(q, filters: f) }.value
            if Task.isCancelled { return }
            self?.results = r
            self?.searchedQuery = q
            self?.searching = false
        }
    }

    /// Synchronous search for automation (waits for results).
    func searchNow(_ q: String) {
        searchTask?.cancel()
        query = q
        searchTask?.cancel()
        results = library?.search(q, filters: filters) ?? []
        searchedQuery = q
        searching = false
    }

    // MARK: navigation

    func open(_ w: WorkSummary) {
        cancelUpNext()
        queue = nil          // opened from the library, not from a playlist
        switch w.kind {
        case .interactive: path.append(.piece(w.id))
        case .imported: path.append(.userPiece(-w.id))
        case .pdf, .pdfOther: path.append(.imslp(w.id))
        }
        user.touch(stableKey(w))
        refreshUserLists()
    }

    func openPDF(_ pdf: DownloadedPDF) { path.append(.pdf(pdf.id)) }

    func back() {
        cancelUpNext()
        if !path.isEmpty { path.removeLast() }
    }

    func pieceModel(for route: Route) -> PieceModel? {
        if let m = pieceCache[route] { return m }
        let m: PieceModel?
        switch route {
        case .piece(let id):
            guard let lib = library, let w = lib.work(id) else { return nil }
            m = PieceModel(app: self, work: w, source: .library(lib))
        case .userPiece(let id):
            guard let p = user.piece(id) else { return nil }
            let w = WorkSummary(id: -id, title: p.piece.title, composer: p.piece.composer, category: "My Music", kind: .imported,
                                difficulty: nil, key: "", seconds: nil, versions: 1, hasAccompaniment: p.accompaniment != nil,
                                lineOrigin: p.piece.origin, imslpID: nil)
            m = PieceModel(app: self, work: w, source: .user(mei: p.mei, accompaniment: p.accompaniment, meta: p.meta))
        default: m = nil
        }
        // keep only the most recent piece alive (audio + Verovio memory)
        pieceCache = [:]
        if let m { pieceCache[route] = m }
        return m
    }

    func playback() throws -> PlaybackEngine {
        if let e = playbackEngine { return e }
        let e = try PlaybackEngine(output: options.silent ? .silent : .speakers)
        playbackEngine = e
        return e
    }

    var builtInScreenMissing = false

    // MARK: play to search

    func togglePlayToSearch() { listening ? stopListening() : startListening() }

    func startListening() {
        guard let lib = library else { return }
        let input: MelodyListener.Input
        if let f = options.audioInputFile { input = .file(f) }
        else if AudioPolicy.isSilent { showToast("The microphone is off in silent mode"); return }
        else { input = .microphone }
        heardNotes = []
        melodyResults = []
        melodyPanel = true
        if melodyIndexCache == nil {
            Task.detached(priority: .userInitiated) {
                let idx = lib.melodyIndex()
                await MainActor.run { self.melodyIndexCache = idx; self.updateMelodyResults() }
            }
        }
        let begin = { [weak self] in
            guard let self else { return }
            let l = MelodyListener()
            l.onNote = { [weak self] m in
                guard let self, self.listening else { return }
                if let last = self.heardNotes.last, last == m, self.heardNotes.count > 0 { }   // repeated notes are real notes
                self.heardNotes.append(m)
                self.updateMelodyResults()
                if self.heardNotes.count >= 14 { self.stopListening() }
                self.armTimeout(seconds: 2.5)
            }
            do { try l.start(input) } catch { self.showToast(error.localizedDescription); return }
            self.listener = l
            self.listening = true
            self.armTimeout(seconds: 12)
        }
        if case .microphone = input {
            FollowEngine.requestMicrophone { ok in
                if ok { begin() } else { self.showToast("FluteBook needs the microphone to hear you (System Settings › Privacy & Security)") }
            }
        } else { begin() }
    }

    private func armTimeout(seconds: Double) {
        listenTimeout?.cancel()
        listenTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.stopListening() }
        }
    }

    func stopListening() {
        listener?.stop()
        listener = nil
        listening = false
        listenTimeout?.cancel()
        updateMelodyResults()
    }

    func closeMelodyPanel() { stopListening(); melodyPanel = false; heardNotes = []; melodyResults = [] }

    @ObservationIgnored private(set) var melodySearchRunning = false
    var melodyIndexReady: Bool { melodyIndexCache != nil }

    /// One search at a time; when it finishes, it reruns if more notes arrived meanwhile.
    private func updateMelodyResults() {
        guard let idx = melodyIndexCache, let lib = library, heardNotes.count >= 5, !melodySearchRunning else { return }
        let notes = heardNotes
        melodySearchRunning = true
        Task.detached(priority: .userInitiated) {
            let hits = idx.search(pitches: notes, limit: 24)
            let byID = Dictionary(lib.works(ids: hits.map(\.work)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let works = hits.compactMap { byID[$0.work] }
            await MainActor.run {
                self.melodySearchRunning = false
                self.melodyResults = works
                if self.heardNotes != notes { self.updateMelodyResults() }
            }
        }
    }
    var conversion: String?
    // play-to-search
    private(set) var listening = false
    private(set) var heardNotes: [Int] = []
    private(set) var melodyResults: [WorkSummary] = []
    var melodyPanel = false
    @ObservationIgnored private var listener: MelodyListener?
    @ObservationIgnored private var melodyIndexCache: MelodyIndex?
    @ObservationIgnored private var listenTimeout: Task<Void, Never>?
    var browserOverride: URL?
    var browserDismissToken = 0
    var showSettingsSheet = false   // automation: capture Settings inside the main window
    weak var activeBrowser: BrowserModel?
    var reviewPieceID: Int?
    @ObservationIgnored var automationLines: [String] = []
    func automationLog(_ s: String) { if options.isAutomation { automationLines.append(s) } }
}
