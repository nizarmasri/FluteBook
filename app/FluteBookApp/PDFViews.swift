import FluteEngine
import Observation
import PDFKit
import SwiftUI
import WebKit

// MARK: - IMSLP work (PDF tier)

struct ImslpWorkView: View {
    @Environment(AppModel.self) private var app
    let workID: Int
    @State private var browserURL: URL?

    var body: some View {
        if let lib = app.library, let work = lib.work(workID) {
            let info = work.imslpID.flatMap { lib.imslp($0) }
            let key = lib.stableKey(work)
            let pdfs = app.user.pdfs(key: key)
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(work.title).font(DS.title(28)).foregroundStyle(DS.ink)
                        Text([work.composer, info?.opus ?? "", info?.year ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.system(size: 15)).foregroundStyle(DS.muted)
                        if let inst = info?.instrumentation, !inst.isEmpty {
                            Text(inst).font(DS.caption).foregroundStyle(DS.muted)
                        }
                    }
                    if !pdfs.isEmpty {
                        section("Your copies") {
                            ForEach(pdfs) { p in
                                Button { app.openPDF(p) } label: {
                                    HStack {
                                        Image(systemName: "doc.richtext").foregroundStyle(DS.accent)
                                        Text(p.title.isEmpty ? p.fileName : p.title).foregroundStyle(DS.ink)
                                        Spacer()
                                        Text("Open").foregroundStyle(DS.accent)
                                    }
                                    .padding(12).background(DS.card, in: RoundedRectangle(cornerRadius: DS.Radius.s))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    section("On IMSLP") {
                        if let info, !info.flutistFiles.isEmpty {
                            ForEach(Array(info.flutistFiles.prefix(12).enumerated()), id: \.offset) { _, f in
                                HStack(spacing: 10) {
                                    Image(systemName: f.role == "flute_part" ? "music.note" : "doc.text")
                                        .foregroundStyle(f.role == "flute_part" ? DS.accent : DS.muted).frame(width: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(fileTitle(f)).font(.system(size: 13, weight: .medium)).foregroundStyle(DS.ink).lineLimit(1)
                                        Text(fileSubtitle(f))
                                            .font(DS.caption).foregroundStyle(DS.muted).lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 4)
                            }
                        } else {
                            Text("IMSLP lists the scores and parts for this work on its page.").font(DS.body).foregroundStyle(DS.muted)
                        }
                        HStack(spacing: 12) {
                            Button {
                                if let info { browserURL = info.pageURL }
                            } label: { Label("Get the PDF from IMSLP", systemImage: "arrow.down.doc") }
                                .buttonStyle(.borderedProminent).controlSize(.large)
                                .disabled(info == nil)
                            Text("Opens the IMSLP page here. Accept their notice, click a file, and FluteBook keeps the PDF.")
                                .font(DS.caption).foregroundStyle(DS.muted)
                        }
                        .padding(.top, 6)
                    }
                }
                .padding(.horizontal, DS.Space.xl).padding(.vertical, DS.Space.l)
                .frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
            }
            .navigationTitle(work.title)
            .onAppear { if let o = app.browserOverride { browserURL = o; app.browserOverride = nil } }
            .onChange(of: app.browserOverride) { _, o in if let o { browserURL = o; app.browserOverride = nil } }
            .onChange(of: app.browserDismissToken) { _, _ in browserURL = nil }
            .sheet(item: $browserURL) { url in
                ImslpBrowser(startURL: url, workKey: key, workTitle: work.title) { pdf in
                    browserURL = nil
                    if let pdf { app.openPDF(pdf) }
                }
                .environment(app)
                .frame(minWidth: 900, minHeight: 640)
            }
        } else {
            ContentUnavailableView("Not found", systemImage: "doc")
        }
    }

    private static let generic: Set<String> = ["complete score", "complete score and parts", "complete score and part", "score", "parts", "complete parts"]
    private func isGeneric(_ d: String) -> Bool { Self.generic.contains(d.lowercased().trimmingCharacters(in: .whitespaces)) }
    /// Generic descriptions ("Complete Score") make every row look the same: lead with the edition instead.
    private func fileTitle(_ f: ImslpFile) -> String {
        let d = f.description.trimmingCharacters(in: .whitespaces)
        if (d.isEmpty || isGeneric(d)) && !f.publisher.isEmpty { return f.publisher }
        return d.isEmpty ? f.name : d
    }
    private func fileSubtitle(_ f: ImslpFile) -> String {
        let d = f.description.trimmingCharacters(in: .whitespaces)
        let section = f.section.trimmingCharacters(in: CharacterSet(charactersIn: "= "))
        var parts: [String] = []
        if (d.isEmpty || isGeneric(d)) && !f.publisher.isEmpty { if !d.isEmpty { parts.append(d) } }
        else if !f.publisher.isEmpty { parts.append(f.publisher) }
        if !section.isEmpty && section.lowercased() != d.lowercased() && !isGeneric(section) { parts.append(section) }
        parts.append(f.image_type == "Normal Scan" ? "Scan" : f.image_type)
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.muted).textCase(.uppercase)
            c()
        }
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

/// In-app browser for IMSLP. The user goes through IMSLP's own pages; PDFs they open are captured into the library.
struct ImslpBrowser: View {
    @Environment(AppModel.self) private var app
    let startURL: URL
    let workKey: String
    let workTitle: String
    let done: (DownloadedPDF?) -> Void
    @State private var browser = BrowserModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { browser.web.goBack() } label: { Image(systemName: "chevron.left") }.disabled(!browser.canGoBack)
                Text(browser.title.isEmpty ? startURL.host() ?? "" : browser.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer()
                if let p = browser.progress { ProgressView(value: p).frame(width: 120) }
                Text(browser.status).font(DS.caption).foregroundStyle(DS.muted)
                Button("Done") { done(nil) }.keyboardShortcut(.cancelAction)
            }
            .padding(10)
            Divider()
            BrowserView(model: browser)
        }
        .onAppear {
            app.activeBrowser = browser
            browser.configure(folder: app.user.pdfFolder) { url, name in
                let id = app.user.addPDF(key: workKey, fileName: name, path: url.path, title: workTitle)
                app.automationLog("pdf-captured \(url.lastPathComponent)")
                done(app.user.pdfs(key: workKey).first { $0.id == id })
            }
            browser.load(startURL)
        }
    }
}

@MainActor @Observable
final class BrowserModel: NSObject, WKNavigationDelegate, WKDownloadDelegate {
    let web: WKWebView
    var title = ""
    var canGoBack = false
    var status = ""
    var progress: Double?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var onPDF: ((URL, String) -> Void)?
    @ObservationIgnored private var destinations: [ObjectIdentifier: URL] = [:]

    override init() {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        web.navigationDelegate = self
    }

    func configure(folder: URL, onPDF: @escaping (URL, String) -> Void) { self.folder = folder; self.onPDF = onPDF }
    func load(_ url: URL) { web.load(URLRequest(url: url)) }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        title = webView.title ?? ""
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let mime = response.response.mimeType ?? ""
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        if mime == "application/pdf" || disposition.lowercased().contains("attachment") || response.response.url?.pathExtension.lowercased() == "pdf" {
            return .download
        }
        return response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        guard let folder else { return nil }
        var name = suggestedFilename.isEmpty ? "score.pdf" : suggestedFilename
        if !name.lowercased().hasSuffix(".pdf") { name += ".pdf" }
        var url = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent((name as NSString).deletingPathExtension + " \(n).pdf"); n += 1
        }
        destinations[ObjectIdentifier(download)] = url
        status = "Downloading…"
        progress = 0
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        progress = nil
        guard let url = destinations[ObjectIdentifier(download)] else { return }
        // keep only real PDFs (IMSLP sometimes serves an HTML page instead)
        if let h = try? FileHandle(forReadingFrom: url), let head = try? h.read(upToCount: 5), String(data: head, encoding: .ascii) == "%PDF-" {
            status = "Saved"
            onPDF?(url, url.lastPathComponent)
        } else {
            try? FileManager.default.removeItem(at: url)
            status = "That wasn't a PDF — try another link"
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        progress = nil
        status = "Download failed"
    }
}

struct BrowserView: NSViewRepresentable {
    let model: BrowserModel
    func makeNSView(context: Context) -> WKWebView { model.web }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

// MARK: - PDF reader (rolling two-page spread, timed advance, pedal)

@MainActor @Observable
final class PDFReaderModel {
    let pdf: DownloadedPDF
    let document: PDFDocument?
    private(set) var slots: [Int?] = [0, 1]   // page indices shown left/right
    private(set) var current = 0
    var spread = 2
    var secondsPerPage: Double = 40
    private(set) var autoAdvance = false
    @ObservationIgnored private var timer: Timer?

    init(pdf: DownloadedPDF) {
        self.pdf = pdf
        document = PDFDocument(url: URL(fileURLWithPath: pdf.path))
        slots = [0, (document?.pageCount ?? 0) > 1 ? 1 : nil]
    }

    var pageCount: Int { document?.pageCount ?? 0 }

    func turn(_ delta: Int) {
        let first = slots.compactMap { $0 }.min() ?? 0
        show(first + delta * spread)
    }

    func show(_ page: Int) {
        let p = max(0, min(page, max(0, pageCount - max(1, spread))))
        current = p
        slots = spread == 2 ? [p, p + 1 < pageCount ? p + 1 : nil] : [p, nil]
    }

    /// Rolling turn: the page you're now reading stays put; the other slot becomes the next page.
    func advance() {
        guard pageCount > 0 else { return }
        let next = current + 1
        guard next < pageCount else { stopAuto(); return }
        if spread == 1 { show(next); return }
        current = next
        if let i = slots.firstIndex(of: next) {
            let other = 1 - i
            let follow = next + 1 < pageCount ? next + 1 : nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, self.current == next else { return }
                self.slots[other] = follow
            }
        } else { show(next) }
    }

    func toggleAuto() { autoAdvance ? stopAuto() : startAuto() }
    func startAuto() {
        autoAdvance = true
        timer?.invalidate()
        let t = Timer(timeInterval: secondsPerPage, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.advance() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stopAuto() { autoAdvance = false; timer?.invalidate(); timer = nil }
    func nudgeSpeed(_ steps: Int) {
        secondsPerPage = max(5, min(240, secondsPerPage - Double(steps) * 5))
        if autoAdvance { startAuto() }
    }
}

struct PDFReaderView: View {
    @Environment(AppModel.self) private var app
    let pdfID: Int
    @State private var model: PDFReaderModel?

    var body: some View {
        Group {
            if let model, model.document != nil {
                PDFReaderScreen(model: model)
            } else {
                ContentUnavailableView("This PDF couldn't be opened", systemImage: "doc")
            }
        }
        .onAppear {
            if model == nil, let p = app.user.allPDFs().first(where: { $0.id == pdfID }) { model = PDFReaderModel(pdf: p) }
            app.activePDF = model
        }
        .onDisappear { model?.stopAuto(); if app.activePDF === model { app.activePDF = nil } }
    }
}

struct PDFReaderScreen: View {
    @Bindable var model: PDFReaderModel

    var body: some View {
        GeometryReader { geo in
            let spread = geo.size.width >= 1000 && model.pageCount > 1 ? 2 : 1
            ZStack(alignment: .bottom) {
                DS.paper
                HStack(spacing: 24) {
                    ForEach(0..<spread, id: \.self) { i in
                        if let p = model.slots[i], let page = model.document?.page(at: p) {
                            PDFPageImage(page: page, size: CGSize(width: (geo.size.width - 80) / CGFloat(spread), height: geo.size.height - 90))
                                .overlay(alignment: .topLeading) {
                                    Text("Page \(p + 1) of \(model.pageCount)")
                                        .font(DS.caption).foregroundStyle(p == model.current ? DS.ink : DS.muted)
                                        .offset(y: -18)
                                }
                        } else {
                            Color.clear
                        }
                    }
                }
                .padding(.horizontal, 28).padding(.top, 30).padding(.bottom, 72)
                HStack(spacing: 10) {
                    Button { model.toggleAuto() } label: {
                        Image(systemName: model.autoAdvance ? "pause.fill" : "play.fill")
                            .frame(width: 36, height: 36).background(DS.accent, in: Circle()).foregroundStyle(.white)
                    }.buttonStyle(.plain).help("Turn pages automatically (Space)")
                    Text("\(Int(model.secondsPerPage)) s per page").font(.system(size: 13, weight: .medium)).monospacedDigit()
                    Button { model.nudgeSpeed(-1) } label: { Image(systemName: "tortoise") }.buttonStyle(.borderless).help("Slower (↓)")
                    Button { model.nudgeSpeed(1) } label: { Image(systemName: "hare") }.buttonStyle(.borderless).help("Faster (↑)")
                    Divider().frame(height: 20)
                    Button { model.turn(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
                    Button { model.turn(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.borderless)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(DS.hairline))
                .padding(.bottom, 14)
            }
            .onAppear { model.spread = spread; model.show(model.current) }
            .onChange(of: spread) { _, s in model.spread = s; model.show(model.current) }
        }
        .navigationTitle(model.pdf.title.isEmpty ? model.pdf.fileName : model.pdf.title)
    }
}

struct PDFPageImage: View {
    let page: PDFPage
    let size: CGSize
    var body: some View {
        let bounds = page.bounds(for: .mediaBox)
        let scale = min(size.width / max(1, bounds.width), size.height / max(1, bounds.height))
        let target = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        Image(nsImage: page.thumbnail(of: CGSize(width: target.width * 2, height: target.height * 2), for: .mediaBox))
            .resizable().interpolation(.high)
            .frame(width: target.width, height: target.height)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(ObjectIdentifier(page))
            .transition(.opacity)
    }
}

// MARK: - My Music

struct MyMusicView: View {
    @Environment(AppModel.self) private var app
    @State private var refresh = 0

    var body: some View {
        let pieces = app.user.pieces()
        let pdfs = app.user.allPDFs()
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                HStack {
                    Text("My Music").font(DS.title(26))
                    Spacer()
                    Button { app.presentImport() } label: { Label("Import…", systemImage: "square.and.arrow.down") }
                        .help("MusicXML, MXL, ABC or MEI (⌘O)")
                }
                if pieces.isEmpty && pdfs.isEmpty {
                    ContentUnavailableView("Nothing here yet", systemImage: "tray",
                                           description: Text("Import MusicXML or ABC files, or save PDFs from IMSLP. Drag files onto this window to import."))
                        .frame(maxWidth: .infinity).padding(.top, 40)
                }
                if !pieces.isEmpty {
                    Text("Scores").font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.muted).textCase(.uppercase)
                    LazyVStack(spacing: 2) {
                        ForEach(pieces) { p in
                            WorkRow(work: WorkSummary(id: -p.id, title: p.title, composer: p.composer, category: p.origin == "omr" ? "Converted from PDF" : "Imported",
                                                      kind: .imported, difficulty: nil, key: "", seconds: nil, versions: 1, hasAccompaniment: false,
                                                      lineOrigin: p.origin, imslpID: nil))
                            .contextMenu { Button("Delete", role: .destructive) { app.user.deletePiece(p.id); refresh += 1 } }
                        }
                    }
                }
                if !pdfs.isEmpty {
                    Text("PDFs").font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.muted).textCase(.uppercase)
                    LazyVStack(spacing: 2) {
                        ForEach(pdfs) { p in
                            HStack {
                                Button { app.openPDF(p) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "doc.richtext").foregroundStyle(DS.accent).frame(width: 30, height: 30)
                                            .background(DS.accent.opacity(0.12), in: Circle())
                                        Text(p.title.isEmpty ? p.fileName : p.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.ink)
                                        Spacer()
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if app.canConvert {
                                    Button("Make playable") { app.convertPDF(p) }
                                        .buttonStyle(.bordered).controlSize(.small)
                                        .help("Read the notes from this PDF (works best on a single flute part)")
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .contextMenu { Button("Delete", role: .destructive) { app.user.deletePDF(p.id); refresh += 1 } }
                        }
                    }
                }
                if let job = app.conversion {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(job).font(DS.body).foregroundStyle(DS.muted)
                    }
                }
            }
            .padding(.horizontal, DS.Space.xl).padding(.vertical, DS.Space.l)
            .frame(maxWidth: 1040, alignment: .leading).frame(maxWidth: .infinity)
            .id(refresh)
        }
        .navigationTitle("My Music")
    }
}
