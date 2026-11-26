import FluteEngine
import SwiftUI

// MARK: - Playlist screen

struct PlaylistView: View {
    @Environment(AppModel.self) private var app
    let playlistID: Int

    var body: some View {
        let _ = app.playlistRevision          // re-read when the playlist changes
        let entries = app.playlistWorks(playlistID)
        let name = app.playlistName(playlistID)
        VStack(alignment: .leading, spacing: 0) {
            header(name: name, works: entries.map(\.work))
                .padding(.horizontal, DS.Space.xl).padding(.top, DS.Space.l).padding(.bottom, DS.Space.m)
                .frame(maxWidth: 1040, alignment: .leading).frame(maxWidth: .infinity)
            if entries.isEmpty {
                ContentUnavailableView {
                    Label("Nothing here yet", systemImage: "music.note.list")
                } description: {
                    Text("Right-click any piece and choose Add to Playlist, or use the playlist button while a piece is open.")
                }
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(entries.enumerated()), id: \.element.entry.id) { i, e in
                        PlaylistRow(index: i, work: e.work, isCurrent: app.queue?.playlistID == playlistID && app.queue?.index == i) {
                            app.playPlaylist(playlistID, from: i, mode: nil)
                        } remove: {
                            app.removeFromPlaylist(playlistID, entry: e.entry.id)
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 1, leading: 0, bottom: 1, trailing: 0))
                    }
                    .onMove { app.movePlaylist(playlistID, from: $0, to: $1) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, DS.Space.xl - 10)
                .frame(maxWidth: 1040).frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(name)
    }

    private func header(name: String, works: [WorkSummary]) -> some View {
        HStack(alignment: .bottom, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PLAYLIST").font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.muted)
                Text(name).font(.system(size: 28, weight: .bold)).foregroundStyle(DS.ink).lineLimit(1)
                Text(summary(works)).font(DS.body).foregroundStyle(DS.muted)
            }
            Spacer()
            if !works.isEmpty {
                Button { app.playPlaylist(playlistID, from: 0, mode: .play) } label: {
                    Label("Play All", systemImage: "play.fill").padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .help("Play every piece in order; the next one starts by itself")
            }
            Menu {
                if !works.isEmpty {
                    Button("Follow All (listens to you)") { app.playPlaylist(playlistID, from: 0, mode: .follow) }
                    Divider()
                }
                Button("Rename…") { app.askRenamePlaylist(playlistID) }
                Button("Delete Playlist…", role: .destructive) { app.askDeletePlaylist(playlistID) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 22, height: 22)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .controlSize(.large)
            .help("More")
        }
    }

    private func summary(_ works: [WorkSummary]) -> String {
        let n = works.count
        var s = n == 1 ? "1 piece" : "\(n) pieces"
        let secs = works.compactMap(\.seconds).reduce(0, +)
        if secs > 0 {
            let m = Int((secs / 60).rounded())
            s += m >= 60 ? " · \(m / 60) h \(m % 60) min" : " · \(max(1, m)) min"
        }
        return s
    }
}

struct PlaylistRow: View {
    @Environment(AppModel.self) private var app
    let index: Int
    let work: WorkSummary
    let isCurrent: Bool
    let open: () -> Void
    let remove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(isCurrent ? DS.accent : DS.muted)
                .frame(width: 26, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(work.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(isCurrent ? DS.accent : DS.ink).lineLimit(1)
                Text(subtitle).font(DS.caption).foregroundStyle(DS.muted).lineLimit(1)
            }
            Spacer(minLength: 12)
            DifficultyDots(level: work.difficulty)
            Text(formatDuration(work.seconds)).font(DS.caption.monospacedDigit()).foregroundStyle(DS.muted).frame(width: 38, alignment: .trailing)
            Button(action: remove) {
                Image(systemName: "minus.circle").font(.system(size: 14)).foregroundStyle(DS.muted)
            }
            .buttonStyle(.plain)
            .opacity(hover ? 1 : 0)
            .help("Remove from playlist")
            .accessibilityLabel("Remove \(work.title) from playlist")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(hover ? DS.card : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.s))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { hover = $0 }
        .contextMenu {
            Button("Open") { open() }
            Button(app.isFavorite(work) ? "Remove from Favorites" : "Add to Favorites") { app.toggleFavorite(work) }
            Divider()
            Button("Remove from Playlist", role: .destructive, action: remove)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(index + 1). \(work.title), \(work.composer)")
        .accessibilityAddTraits(.isButton)
    }

    private var subtitle: String {
        var parts: [String] = []
        if !work.composer.isEmpty { parts.append(work.composer) }
        parts.append(work.kind == .pdf || work.kind == .pdfOther ? "PDF" : work.category)
        return parts.joined(separator: " · ")
    }
}

// MARK: - Adding to playlists

/// Menu items: every playlist, then "New Playlist…".
struct AddToPlaylistItems: View {
    @Environment(AppModel.self) private var app
    let work: WorkSummary
    var body: some View {
        ForEach(app.playlists) { p in
            Button(p.name) { app.add(work, toPlaylist: p.id) }
        }
        if !app.playlists.isEmpty { Divider() }
        Button("New Playlist…") { app.askNewPlaylist(adding: work) }
    }
}

// MARK: - Play-through controls on the piece screen

/// "◀︎  2 of 5  ▶︎" in the transport bar while a playlist plays through.
struct QueueControls: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if app.queueIsActive, let q = app.queue {
            HStack(spacing: 2) {
                Button { app.queueStep(-1) } label: { Image(systemName: "backward.end.fill").frame(width: 26, height: 26) }
                    .disabled(q.index == 0)
                    .help("Previous in “\(q.name)”")
                Text("\(q.index + 1) of \(q.works.count)")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(DS.muted)
                    .help(q.name)
                Button { app.queueStep(1) } label: { Image(systemName: "forward.end.fill").frame(width: 26, height: 26) }
                    .disabled(q.next == nil)
                    .help(q.next.map { "Next: \($0.title)" } ?? "Last piece")
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .padding(.horizontal, 6)
            .frame(height: 34)
            .background(DS.card.opacity(0.6), in: Capsule())
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Playlist \(q.name), piece \(q.index + 1) of \(q.works.count)")
        }
    }
}

/// Shown when a piece ends inside a playlist: the next one starts after a short pause to breathe and turn around.
struct UpNextCard: View {
    @Environment(AppModel.self) private var app
    let upNext: UpNext
    var body: some View {
        VStack(spacing: 10) {
            Text("UP NEXT\(app.queue.map { " IN \($0.name.uppercased())" } ?? "")")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.muted).lineLimit(1)
            Text(upNext.work.title).font(.system(size: 22, weight: .bold)).foregroundStyle(DS.ink).lineLimit(2).multilineTextAlignment(.center)
            if !upNext.work.composer.isEmpty {
                Text(upNext.work.composer).font(DS.body).foregroundStyle(DS.muted)
            }
            Text("Starting in \(upNext.remaining)…").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(DS.accent)
                .padding(.top, 2)
            HStack(spacing: 10) {
                Button("Stop") { app.cancelUpNext() }.buttonStyle(.bordered).help("Stay on this piece (Esc)")
                Button("Start Now") { app.playUpNextNow() }.buttonStyle(.borderedProminent).help("Space")
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .padding(.horizontal, 32).padding(.vertical, 24)
        .frame(minWidth: 320, maxWidth: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(DS.hairline))
        .shadow(color: .black.opacity(0.12), radius: 24, y: 8)
        .transition(.scale(scale: 0.96).combined(with: .opacity))
    }
}
