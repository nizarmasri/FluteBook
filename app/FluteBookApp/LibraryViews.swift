import FluteCore
import FluteEngine
import SwiftUI

// MARK: - Home

struct HomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                HStack(spacing: 12) {
                    SearchField()
                    PlayToSearchButton()
                }
                if app.melodyPanel {
                    MelodyPanel()
                } else if !app.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    SearchResults()
                } else {
                    let recents = app.works(forKeys: app.recentKeys)
                    if !recents.isEmpty { Shelf(title: "Continue", works: recents) }
                    let favs = app.works(forKeys: Array(app.favoriteKeys.prefix(12)))
                    if !favs.isEmpty { Shelf(title: "Favorites", works: favs) }
                    BrowseGrid()
                    Text("Scores from the MuseScore community (PDMX, CC BY 4.0) and The Session (ODbL); classical PDFs via IMSLP.")
                        .font(DS.caption).foregroundStyle(DS.muted)
                        .padding(.top, DS.Space.s)
                }
            }
            .padding(.horizontal, DS.Space.xl)
            .padding(.vertical, DS.Space.l)
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Library")
    }
}

struct SearchField: View {
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var app = app
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(DS.muted)
            TextField("Search \(app.totalWorks.formatted()) pieces, composers and tunes", text: $app.query)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .focused($focused)
                .onSubmit { if let first = app.results.first { app.open(first) } }
                .accessibilityIdentifier("search")
            if app.searching { ProgressView().controlSize(.small) }
            if !app.query.isEmpty {
                Button { app.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(DS.muted) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background(DS.card, in: RoundedRectangle(cornerRadius: DS.Radius.m))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(focused ? DS.accent.opacity(0.55) : DS.hairline, lineWidth: 1))
        .onAppear { if !app.options.isAutomation { focused = true } }
        .onChange(of: app.focusSearchToken) { _, _ in focused = true }
    }
}

struct SearchResults: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(spacing: DS.Space.m) {
                Picker("", selection: $app.filters.interactiveOnly) {
                    Text("All").tag(false)
                    Text("Playable").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
                .labelsHidden()
                Menu {
                    Button("All categories") { app.filters.category = nil }
                    Divider()
                    ForEach(app.categories) { c in Button(c.name) { app.filters.category = c.name } }
                } label: {
                    Text(app.filters.category ?? "All categories")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Spacer()
                if !app.searching {
                    Text(app.results.count >= 80 ? "Top 80" : "\(app.results.count) result\(app.results.count == 1 ? "" : "s")")
                        .font(DS.caption).foregroundStyle(DS.muted)
                }
            }
            if app.results.isEmpty && !app.searching && !app.searchedQuery.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nothing found for “\(app.searchedQuery)”").font(.system(size: 15, weight: .semibold))
                    Text("Try fewer words, the composer's surname, or a different spelling. You can also import a file under My Music.")
                        .font(DS.body).foregroundStyle(DS.muted)
                }
                .padding(.vertical, DS.Space.l)
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(app.results) { w in WorkRow(work: w) }
                }
            }
        }
    }
}

struct WorkRow: View {
    @Environment(AppModel.self) private var app
    let work: WorkSummary
    @State private var hover = false

    var body: some View {
        Button { app.open(work) } label: {
            HStack(spacing: 12) {
                Image(systemName: work.kind == .interactive || work.kind == .imported ? "music.note" : "doc.text")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(work.kind == .pdfOther ? DS.muted : DS.accent)
                    .frame(width: 30, height: 30)
                    .background((work.kind == .pdfOther ? DS.hairline : DS.accent.opacity(0.12)), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(work.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.ink).lineLimit(1)
                    Text(subtitle).font(DS.caption).foregroundStyle(DS.muted).lineLimit(1)
                }
                Spacer(minLength: 12)
                DifficultyDots(level: work.difficulty)
                Text(Pitch.keyName(work.key, naming: app.settings.noteNaming)).font(DS.caption).foregroundStyle(DS.muted).frame(width: 84, alignment: .trailing).lineLimit(1)
                Text(formatDuration(work.seconds)).font(DS.caption.monospacedDigit()).foregroundStyle(DS.muted).frame(width: 38, alignment: .trailing)
                if work.kind == .pdf || work.kind == .pdfOther {
                    Text("PDF").font(.system(size: 10, weight: .semibold)).foregroundStyle(DS.muted)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(Capsule().stroke(DS.hairline))
                } else {
                    Color.clear.frame(width: 31, height: 1)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(hover ? DS.card : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.s))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu {
            Button(app.isFavorite(work) ? "Remove from Favorites" : "Add to Favorites") { app.toggleFavorite(work) }
            Menu("Add to Playlist") { AddToPlaylistItems(work: work) }
        }
        .accessibilityLabel("\(work.title), \(work.composer)")
    }

    private var subtitle: String {
        var parts: [String] = []
        if !work.composer.isEmpty { parts.append(work.composer) }
        parts.append(work.category)
        if work.kind == .pdfOther { parts.append("score on IMSLP") }
        else if work.kind == .pdf { parts.append("flute PDF on IMSLP") }
        else if work.hasAccompaniment { parts.append("with accompaniment") }
        if work.versions > 1 { parts.append("\(work.versions) versions") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Play to search

struct PlayToSearchButton: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Button { app.togglePlayToSearch() } label: {
            Image(systemName: app.listening ? "stop.fill" : "mic")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 50, height: 50)
                .foregroundStyle(app.listening ? .white : DS.accent)
                .background(app.listening ? AnyShapeStyle(DS.accent) : AnyShapeStyle(DS.card), in: RoundedRectangle(cornerRadius: DS.Radius.m))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(DS.hairline))
        }
        .buttonStyle(.plain)
        .help("Play to search: play the first few notes on your flute")
        .accessibilityLabel(app.listening ? "Stop listening" : "Play to search")
    }
}

struct MelodyPanel: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(app.listening ? "Listening — play the opening of the tune" : "What you played")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                if !app.listening {
                    Button("Play again") { app.startListening() }.buttonStyle(.bordered)
                }
                Button("Close") { app.closeMelodyPanel() }.buttonStyle(.borderless)
            }
            if app.heardNotes.isEmpty {
                Text(app.listening ? "Waiting for the first note…" : "No notes heard. Play a little louder, close to the Mac.")
                    .font(DS.body).foregroundStyle(DS.muted)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(app.heardNotes.enumerated()), id: \.offset) { _, m in
                            Text(Pitch.name(m, naming: app.settings.noteNaming)).font(.system(size: 12, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(DS.accent.opacity(0.14), in: Capsule())
                        }
                    }
                }
            }
            if app.heardNotes.count >= 5 {
                if app.melodyResults.isEmpty {
                    Text(app.listening ? "Searching…" : "No tune in the library starts like that. Try the very beginning, or a few more notes.")
                        .font(DS.body).foregroundStyle(DS.muted)
                } else {
                    Text("Tunes that start like this").font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.muted).textCase(.uppercase)
                    LazyVStack(spacing: 2) { ForEach(app.melodyResults) { WorkRow(work: $0) } }
                }
            } else if !app.heardNotes.isEmpty {
                Text("Keep going — a few more notes…").font(DS.caption).foregroundStyle(DS.muted)
            }
        }
    }
}

// MARK: - Shelves and browse

struct Shelf: View {
    let title: String
    let works: [WorkSummary]
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s + 4) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.muted).textCase(.uppercase)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) { ForEach(works) { WorkCard(work: $0) } }
            }
        }
    }
}

struct WorkCard: View {
    @Environment(AppModel.self) private var app
    let work: WorkSummary
    @State private var hover = false
    var body: some View {
        Button { app.open(work) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: work.kind == .pdf || work.kind == .pdfOther ? "doc.text" : "music.note")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.accent)
                Spacer(minLength: 0)
                Text(work.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.ink)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Text(work.composer.isEmpty ? work.category : work.composer).font(DS.caption).foregroundStyle(DS.muted).lineLimit(1)
            }
            .padding(12)
            .frame(width: 176, height: 104, alignment: .leading)
            .background(DS.card, in: RoundedRectangle(cornerRadius: DS.Radius.m))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(hover ? DS.accent.opacity(0.5) : DS.hairline))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct BrowseGrid: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s + 4) {
            Text("Browse").font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.muted).textCase(.uppercase)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                ForEach(app.categories) { c in
                    Button { app.sidebar = .category(c.name) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: DS.symbol(for: c.name)).font(.system(size: 16, weight: .medium))
                                .foregroundStyle(DS.accent).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.ink)
                                Text(c.count.formatted()).font(DS.caption).foregroundStyle(DS.muted)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(DS.card, in: RoundedRectangle(cornerRadius: DS.Radius.m))
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(DS.hairline))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Category

struct CategoryView: View {
    @Environment(AppModel.self) private var app
    let category: String
    @State private var sort: BrowseSort = .popular
    @State private var playableOnly = false
    @State private var works: [WorkSummary] = []
    @State private var exhausted = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    Label(category, systemImage: DS.symbol(for: category))
                        .font(DS.title(26)).foregroundStyle(DS.ink)
                    Spacer()
                }
                HStack(spacing: DS.Space.m) {
                    Picker("", selection: $sort) { ForEach(BrowseSort.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 300)
                    Toggle("Playable only", isOn: $playableOnly).toggleStyle(.checkbox)
                    Spacer()
                    if let c = app.categories.first(where: { $0.name == category }) {
                        Text("\(c.count.formatted()) pieces").font(DS.caption).foregroundStyle(DS.muted)
                    }
                }
                LazyVStack(spacing: 2) {
                    ForEach(works) { w in WorkRow(work: w).onAppear { if w.id == works.last?.id { loadMore() } } }
                }
            }
            .padding(.horizontal, DS.Space.xl).padding(.vertical, DS.Space.l)
            .frame(maxWidth: 1040, alignment: .leading).frame(maxWidth: .infinity)
        }
        .navigationTitle(category)
        .onAppear { reload() }
        .onChange(of: category) { _, _ in reload() }
        .onChange(of: sort) { _, _ in reload() }
        .onChange(of: playableOnly) { _, _ in reload() }
    }

    private func reload() {
        works = app.library?.browse(category: category, sort: sort, interactiveOnly: playableOnly, offset: 0, limit: 100) ?? []
        exhausted = works.count < 100
    }
    private func loadMore() {
        guard !exhausted else { return }
        let more = app.library?.browse(category: category, sort: sort, interactiveOnly: playableOnly, offset: works.count, limit: 100) ?? []
        exhausted = more.count < 100
        works += more
    }
}

// MARK: - Favorites, My Music

struct FavoritesView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let works = app.works(forKeys: app.favoriteKeys)
        Group {
            if works.isEmpty {
                ContentUnavailableView("No favorites yet", systemImage: "star",
                                       description: Text("Press ⌘D while a piece is open, or right-click any piece."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(works) { WorkRow(work: $0) } }
                        .padding(.horizontal, DS.Space.xl).padding(.vertical, DS.Space.l)
                        .frame(maxWidth: 1040).frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Favorites")
    }
}
