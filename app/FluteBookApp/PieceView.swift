import FluteCore
import FluteEngine
import PDFKit
import SwiftUI

struct PieceView: View {
    @Environment(AppModel.self) private var app
    let route: Route
    @State private var model: PieceModel?

    var body: some View {
        Group {
            if let model { PieceScreen(model: model) }
            else { ContentUnavailableView("This piece isn't in the library anymore", systemImage: "music.note") }
        }
        .onAppear {
            if model == nil { model = app.pieceModel(for: route) }
            app.activePiece = model
            if let p = app.pendingAutoplay, p.route == route {
                app.pendingAutoplay = nil
                model?.autoplayMode = p.mode
                model?.startAutoplayIfNeeded()
            }
        }
        .onDisappear {
            model?.close()
            if app.activePiece === model { app.activePiece = nil }
        }
    }
}

struct PieceScreen: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: PieceModel
    @State private var barVisible = true
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 0) {
            if model.showSource, let pdf = model.sourcePDF {
                PDFKitView(url: pdf)
                    .frame(minWidth: 320, idealWidth: 520)
                Divider()
            }
            scoreArea
                .padding(.top, model.flaggedMeasures.isEmpty && model.sourcePDF == nil ? 0 : 40)
            if model.showFingering {
                FingeringPanel(midi: model.displayedNote?.midi) { model.showFingering = false }
                    .padding(.top, 14).padding(.trailing, 16).padding(.leading, 4)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if !model.flaggedMeasures.isEmpty || model.sourcePDF != nil {
                ReviewBanner(model: model).padding(.top, 10)
            }
        }
    }

    private var scoreArea: some View {
        ZStack(alignment: .bottom) {
            DS.paper
            ScoreWebView(bridge: model.bridge)
                .opacity(model.state == .ready ? 1 : 0)
            switch model.state {
            case .loading: ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let msg): ContentUnavailableView("Couldn't open this score", systemImage: "exclamationmark.triangle", description: Text(msg))
            case .ready: EmptyView()
            }
            if let next = app.upNext {
                UpNextCard(upNext: next)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(spacing: 12) {
                CountInView(phase: model.phase)
                TransportBar(model: model, showTempo: $model.showTempoPopover, showTranspose: $model.showTransposePopover)
                    .opacity(barVisible ? 1 : 0)
                    .allowsHitTesting(barVisible)
            }
            .padding(.bottom, 14)
        }
        .overlay(alignment: .top) {
            if let err = model.lastError {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    Text(err).font(DS.body).foregroundStyle(DS.ink)
                    Button("OK") { model.lastError = nil }.buttonStyle(.borderless)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.m))
                .padding(.top, 12)
            }
        }
        .animation(DS.motion, value: model.showFingering)
        .animation(DS.motion, value: app.upNext != nil)
        .animation(.easeInOut(duration: 0.35), value: barVisible)
        .onContinuousHover { _ in poke() }
        .onChange(of: model.isPlaying) { _, _ in poke() }
        .onChange(of: model.isFollowing) { _, _ in poke() }
        .navigationTitle(model.title)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu { AddToPlaylistItems(work: model.work) } label: { Image(systemName: "text.badge.plus") }
                    .help("Add to Playlist")
                    .accessibilityLabel("Add to Playlist")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { app.toggleFavorite(model.work) } label: {
                    Image(systemName: app.isFavorite(model.work) ? "star.fill" : "star")
                }
                .help(app.isFavorite(model.work) ? "Remove from Favorites (⌘D)" : "Add to Favorites (⌘D)")
            }
        }
        .background(DS.paper)
    }

    private var subtitle: String {
        var parts: [String] = []
        if model.sourcePDF != nil { parts.append("Converted from PDF") }
        if !model.composer.isEmpty { parts.append(model.composer) }
        if let v = model.version { parts.append(Pitch.keyName(v.key, naming: app.settings.noteNaming)) }
        return parts.joined(separator: " · ")
    }

    /// Show the bar on any mouse movement; hide it 2.5 s after the last one while music is running.
    private func poke() {
        barVisible = true
        hideTask?.cancel()
        guard model.isPlaying || model.isFollowing else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled && (model.isPlaying || model.isFollowing) && !model.showTempoPopover && !model.showTransposePopover { barVisible = false }
        }
    }
}

// MARK: - Review of converted PDFs

struct ReviewBanner: View {
    @Bindable var model: PieceModel
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.flaggedMeasures.isEmpty ? "checkmark.seal" : "exclamationmark.triangle")
                .foregroundStyle(model.flaggedMeasures.isEmpty ? DS.accent : Color(red: 0.91, green: 0.57, blue: 0.23))
            Text(message).font(.system(size: 13)).foregroundStyle(DS.ink)
            if model.sourcePDF != nil {
                Button(model.showSource ? "Hide PDF" : "Compare with PDF") { model.showSource.toggle() }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(DS.hairline))
    }
    private var message: String {
        let f = model.flaggedMeasures
        if f.isEmpty { return "Read from a PDF — give it a listen to check" }
        let list = f.prefix(6).joined(separator: ", ") + (f.count > 6 ? "…" : "")
        return "Read from a PDF. Bar\(f.count == 1 ? "" : "s") \(list) may have a wrong note or rhythm (marked in orange)."
    }
}

struct PDFKitView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.document = PDFDocument(url: url)
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = .clear
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {}
}

// MARK: - Count-in

struct CountInView: View {
    let phase: PlaybackEngine.Phase
    var body: some View {
        Group {
            switch phase {
            case .getReady(let ms):
                Text("\(max(1, Int((ms / 1000).rounded(.up))))")
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(DS.ink)
                    .frame(width: 70, height: 56)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.l))
                    .accessibilityLabel("Get ready")
            case .countIn(let beat, let of):
                HStack(spacing: 10) {
                    ForEach(1...max(1, of), id: \.self) { i in
                        Circle().fill(i <= beat ? DS.accent : DS.hairline)
                            .frame(width: i == beat ? 16 : 12, height: i == beat ? 16 : 12)
                    }
                }
                .padding(.horizontal, 18).frame(height: 56)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.l))
                .accessibilityLabel("Count-in beat \(beat) of \(of)")
            default: EmptyView()
            }
        }
        .animation(.easeOut(duration: 0.12), value: phase)
    }
}

// MARK: - Transport bar

struct TransportBar: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: PieceModel
    @Binding var showTempo: Bool
    @Binding var showTranspose: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button { model.togglePlay() } label: {
                ZStack {
                    if model.isFollowing {
                        Circle().fill(DS.accent.opacity(0.18)).frame(width: 36 + CGFloat(min(1, model.followLevel * 25)) * 10)
                    }
                    Image(systemName: playIcon).font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(DS.accent, in: Circle())
                        .foregroundStyle(.white)
                }
                .frame(width: 44, height: 40)
            }
            .buttonStyle(.plain)
            .help(model.mode == .follow ? "Start listening (Space)" : "Play / pause (Space)")
            .accessibilityLabel(model.isPlaying || model.isFollowing ? "Pause" : (model.mode == .follow ? "Listen" : "Play"))

            Button { model.restartFromBeginning() } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(DS.ink.opacity(0.06), in: Circle())
                    .foregroundStyle(DS.ink)
            }
            .buttonStyle(.plain)
            .help("Back to the beginning (R)")
            .accessibilityLabel("Back to the beginning")

            QueueControls()

            pill {
                Button { showTempo.toggle() } label: {
                    Text("\(model.tempoLabel)  ·  \(Int((model.settings.tempoFactor * 100).rounded()))%").monospacedDigit()
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showTempo, arrowEdge: .top) { TempoPopover(model: model) }
                .help("Tempo (↑ ↓)")
            }

            Picker("", selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
                Text("Play").tag(PieceModel.Mode.play)
                Text("Follow").tag(PieceModel.Mode.follow)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 130)
            .help("Play: FluteBook plays and turns pages. Follow: it listens to you and follows. (L)")

            pill {
                Button { showTranspose.toggle() } label: { Text(transposeLabel) }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showTranspose, arrowEdge: .top) { TransposePopover(model: model) }
                    .help("Transpose (T)")
            }

            if model.isFollowing {
                Circle().fill(model.followLost ? DS.muted : (model.followHearing ? DS.accent : DS.hairline))
                    .frame(width: 8, height: 8)
                    .help(model.followLost ? "Lost you — play on, or click a note" : "Listening")
                    .padding(.horizontal, 4)
            }

            MoreMenu(model: model)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(DS.hairline))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }

    private var playIcon: String {
        if model.isPlaying || model.isFollowing { return "pause.fill" }
        return model.mode == .follow ? "mic.fill" : "play.fill"
    }

    private var transposeLabel: String {
        let t = model.settings.transpose
        if t == 0 { return "Key: as written" }
        return "Key: \(t > 0 ? "+" : "−")\(abs(t))"
    }

    @ViewBuilder private func pill<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().font(.system(size: 13, weight: .medium)).foregroundStyle(DS.ink)
            .padding(.horizontal, 12).frame(height: 30)
            .background(DS.ink.opacity(0.06), in: Capsule())
    }
}

struct MoreMenu: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: PieceModel
    var body: some View {
        Menu {
            Toggle("Flute part", isOn: Binding(get: { model.settings.melody }, set: { model.setMelody($0) }))
            if model.hasAccompaniment {
                Toggle("Accompaniment", isOn: Binding(get: { model.settings.accompaniment }, set: { model.setAccompaniment($0) }))
            }
            Toggle("Metronome", isOn: Binding(get: { model.settings.metronome }, set: { model.setMetronome($0) }))
            Toggle("Fingering", isOn: $model.showFingering)
            Divider()
            Button("Set loop start  [") { model.setLoopStart() }
            Button("Set loop end  ]") { model.setLoopEnd() }
            if model.hasLoop { Button("Clear loop") { model.clearLoop() } }
            Divider()
            Picker("View", selection: Binding(get: { model.settings.viewMode }, set: { model.setViewMode($0) })) {
                Text("Two pages").tag("spread")
                Text("Scroll").tag("scroll")
            }
            Button("Bigger notes  ⌘+") { model.zoom(by: 0.1) }
            Button("Smaller notes  ⌘−") { model.zoom(by: -0.1) }
            if model.versions.count > 1 {
                Divider()
                Menu("Versions (\(model.versions.count))") {
                    ForEach(model.versions) { v in
                        Button { model.selectVersion(v) } label: {
                            if v.id == model.version?.id { Label(versionTitle(v), systemImage: "checkmark") } else { Text(versionTitle(v)) }
                        }
                    }
                }
            }
            if model.work.imslpID != nil {
                Divider()
                Button("Score PDFs on IMSLP") { app.path.append(.imslp(model.work.id)) }
            }
            Divider()
            Button("Settings…") { app.showSettingsSheet = true }
            if let v = model.version {
                Divider()
                Text("\(v.originLabel) · \(v.sourceLabel)")
                if !v.url.isEmpty, !app.options.isAutomation, let url = URL(string: v.url) {
                    Button("Open source page") { NSWorkspace.shared.open(url) }
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).frame(width: 30, height: 30)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }

    private func versionTitle(_ v: VersionInfo) -> String {
        var s = "\(v.originLabel) · \(Pitch.keyName(v.key, naming: app.settings.noteNaming))"
        if v.bars > 0 { s += " · \(v.bars) bars" }
        return s + " · \(v.sourceLabel)"
    }
}

// MARK: - Popovers

struct TempoPopover: View {
    @Bindable var model: PieceModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.tempoLabel).font(DS.title(24)).monospacedDigit()
                Spacer()
                Text("\(Int((model.settings.tempoFactor * 100).rounded()))% of written tempo").font(DS.caption).foregroundStyle(DS.muted)
            }
            HStack(spacing: 10) {
                Button { model.nudgeTempo(-1) } label: { Image(systemName: "minus") }
                Slider(value: Binding(get: { model.settings.tempoFactor }, set: { model.setTempo($0) }), in: 0.25...2.0)
                Button { model.nudgeTempo(1) } label: { Image(systemName: "plus") }
            }
            HStack {
                ForEach([0.5, 0.75, 1.0], id: \.self) { f in
                    Button("\(Int(f * 100))%") { model.setTempo(f) }
                        .buttonStyle(.bordered).tint(model.settings.tempoFactor == f ? DS.accent : nil)
                }
            }
        }
        .padding(18).frame(width: 300)
    }
}

struct TransposePopover: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: PieceModel
    private static let intervals = ["unison", "minor 2nd", "major 2nd", "minor 3rd", "major 3rd", "perfect 4th", "tritone",
                                    "perfect 5th", "minor 6th", "major 6th", "minor 7th", "major 7th", "octave"]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Transpose").font(.system(size: 15, weight: .semibold))
            row("Octave", value: octaveText) {
                model.setTranspose(model.settings.transpose - 12)
            } plus: { model.setTranspose(model.settings.transpose + 12) }
            row("Semitone", value: semitoneText) {
                model.setTranspose(model.settings.transpose - 1)
            } plus: { model.setTranspose(model.settings.transpose + 1) }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: model.outOfRange == 0 ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(model.outOfRange == 0 ? DS.accent : .orange)
                Text(rangeText).font(DS.caption).foregroundStyle(DS.muted)
            }
            Button("Back to written key") { model.setTranspose(0) }.disabled(model.settings.transpose == 0)
        }
        .padding(18).frame(width: 300)
    }

    private var octaveText: String { model.settings.transpose / 12 == 0 ? "—" : String(format: "%+d", model.settings.transpose / 12) }
    private var semitoneText: String {
        let t = model.settings.transpose
        if t == 0 { return "As written" }
        let r = abs(t) % 12
        return (t > 0 ? "Up " : "Down ") + (r == 0 ? "\(abs(t) / 12) octave\(abs(t) >= 24 ? "s" : "")" : Self.intervals[r] + (abs(t) > 12 ? " + octave" : ""))
    }
    private var rangeText: String {
        let n = app.settings.noteNaming
        let lo = Pitch.name(model.lowest, naming: n), hi = Pitch.name(model.highest, naming: n)
        return model.outOfRange == 0 ? "Range \(lo)–\(hi): all on the flute" : "Range \(lo)–\(hi): \(model.outOfRange) notes outside the flute's range"
    }

    private func row(_ label: String, value: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack {
            Text(label).frame(width: 70, alignment: .leading)
            Button(action: minus) { Image(systemName: "minus") }
            Text(value).frame(maxWidth: .infinity).monospacedDigit()
            Button(action: plus) { Image(systemName: "plus") }
        }
    }
}
