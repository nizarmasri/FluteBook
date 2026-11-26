import FluteEngine
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        @Bindable var app = app
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 190, ideal: 214, max: 280)
        } detail: {
            NavigationStack(path: $app.path) {
                DetailRoot()
                    .navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
        }
        .onChange(of: app.path) { _, p in
            withAnimation(DS.motion) { columns = p.isEmpty ? .all : .detailOnly }
        }
        .overlay(alignment: .bottom) {
            if let t = app.toast {
                Text(t)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().stroke(DS.hairline))
                    .padding(.bottom, app.activePiece != nil ? 76 : 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(DS.motion, value: app.toast)
        .tint(DS.accent)
        .sheet(isPresented: $app.showSettingsSheet) { SettingsView(onDone: { app.showSettingsSheet = false }).environment(app) }
        .alert(promptTitle, isPresented: Binding(get: { app.playlistPrompt != nil }, set: { if !$0 { app.playlistPrompt = nil } })) {
            if case .delete = app.playlistPrompt {
                Button("Delete", role: .destructive) { app.confirmPlaylistPrompt() }
                Button("Cancel", role: .cancel) { app.playlistPrompt = nil }
            } else {
                TextField("Name", text: $app.playlistPromptText)
                Button(promptAction) { app.confirmPlaylistPrompt() }.keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) { app.playlistPrompt = nil }
            }
        } message: {
            if case .delete = app.playlistPrompt { Text("The pieces stay in your library.") }
        }
    }
}

extension RootView {
    var promptTitle: String {
        switch app.playlistPrompt {
        case .create(let w?): return "Add “\(w.title)” to a New Playlist"
        case .create: return "New Playlist"
        case .rename: return "Rename Playlist"
        case .delete(let id): return "Delete “\(app.playlistName(id))”?"
        case nil: return ""
        }
    }
    var promptAction: String {
        if case .rename = app.playlistPrompt { return "Rename" }
        return "Create"
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        List(selection: $app.sidebar) {
            Label("Library", systemImage: "music.note.house").tag(SidebarItem.home)
            Label("Favorites", systemImage: "star").tag(SidebarItem.favorites)
            Label("My Music", systemImage: "tray.full").tag(SidebarItem.myMusic)
            Section("Playlists") {
                ForEach(app.playlists) { p in
                    Label(p.name, systemImage: "music.note.list").tag(SidebarItem.playlist(p.id))
                        .contextMenu {
                            if p.count > 0 { Button("Play All") { app.playPlaylist(p.id) } ; Divider() }
                            Button("Rename…") { app.askRenamePlaylist(p.id) }
                            Button("Delete Playlist…", role: .destructive) { app.askDeletePlaylist(p.id) }
                        }
                }
                Button { app.askNewPlaylist() } label: {
                    Label("New Playlist", systemImage: "plus").foregroundStyle(DS.muted)
                }
                .buttonStyle(.plain)
                .help("Make a playlist: a practice list or a concert set")
            }
            Section("Browse") {
                ForEach(app.categories) { c in
                    Label(c.name, systemImage: DS.symbol(for: c.name)).tag(SidebarItem.category(c.name))
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            Button { app.showSettingsSheet = true } label: {
                Label("Settings", systemImage: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DS.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
        }
    }
}

struct DetailRoot: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Group {
            if let err = app.libraryError {
                ContentUnavailableView("No library yet", systemImage: "books.vertical", description: Text(err))
            } else {
                switch app.sidebar ?? .home {
                case .home: HomeView()
                case .favorites: FavoritesView()
                case .myMusic: MyMusicView()
                case .category(let c): CategoryView(category: c)
                case .playlist(let id): PlaylistView(playlistID: id)
                }
            }
        }
        .background(DS.paper)
    }
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        // .id: a playlist advancing replaces the route in place; each piece needs its own view state
        case .piece, .userPiece: PieceView(route: route).id(route)
        case .imslp(let id): ImslpWorkView(workID: id).id(route)
        case .pdf(let id): PDFReaderView(pdfID: id).id(route)
        }
    }
}
