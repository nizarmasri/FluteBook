import AppKit
import FluteEngine
import UniformTypeIdentifiers

/// Imports and PDF conversion go through the library builder (same flute-line extraction as the library).
extension AppModel {
    var builderURL: URL { URL(fileURLWithPath: settings.builderPath) }
    var canConvert: Bool { FileManager.default.fileExists(atPath: builderURL.appendingPathComponent("pyproject.toml").path) && Self.uvPath != nil }

    static var uvPath: String? {
        ["\(NSHomeDirectory())/.local/bin/uv", "/opt/homebrew/bin/uv", "/usr/local/bin/uv"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static let importTypes: [UTType] = ["musicxml", "mxl", "xml", "abc", "mei", "krn"].compactMap { UTType(filenameExtension: $0) }

    func presentImport() {
        guard !options.isAutomation else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = Self.importTypes + [.pdf]
        panel.message = "Choose MusicXML, MXL, ABC or MEI files (or PDFs to keep)"
        if panel.runModal() == .OK { importFiles(panel.urls) }
    }

    func importFiles(_ urls: [URL]) {
        for url in urls {
            if url.pathExtension.lowercased() == "pdf" { importPDF(url); continue }
            runBuilder(["convert", url.path], label: "Importing \(url.lastPathComponent)…") { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let json):
                    if let id = self.addPiece(json, origin: "import", source: url.path) {
                        self.showToast("Imported \(json["title"] as? String ?? url.lastPathComponent)")
                        self.path.append(.userPiece(id))
                    }
                case .failure(let e): self.showToast("Couldn't import \(url.lastPathComponent): \(e.localizedDescription)")
                }
            }
        }
    }

    func importPDF(_ url: URL) {
        let dest = user.pdfFolder.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.copyItem(at: url, to: dest)
        let id = user.addPDF(key: "file:" + url.lastPathComponent, fileName: url.lastPathComponent, path: dest.path,
                             title: url.deletingPathExtension().lastPathComponent)
        showToast("Added \(url.lastPathComponent)")
        _ = id
    }

    /// Optical music recognition of a downloaded PDF (Audiveris), then the same extraction as the library.
    func convertPDF(_ pdf: DownloadedPDF) {
        runBuilder(["omr", pdf.path], label: "Reading notes from \(pdf.title.isEmpty ? pdf.fileName : pdf.title)… (about a minute per page)") { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(var json):
                let stem = URL(fileURLWithPath: pdf.path).deletingPathExtension().lastPathComponent
                if (json["title"] as? String ?? stem) == stem, !pdf.title.isEmpty { json["title"] = pdf.title }
                let more = (json["more"] as? [[String: Any]]) ?? []
                json["more"] = nil
                let base = json["title"] as? String ?? pdf.title
                if !more.isEmpty { json["title"] = "\(base) — Mvt. 1" }
                // saved last-to-first so My Music (newest first) lists them 1, 2, 3…
                for (k, var m) in more.enumerated().reversed() {
                    m["title"] = "\(base) — Mvt. \(k + 2)"
                    _ = self.addPiece(m, origin: "omr", source: pdf.path)
                }
                if let id = self.addPiece(json, origin: "omr", source: pdf.path) {
                    let flagged = (json["flagged_measures"] as? [Any])?.count ?? 0
                    self.showToast(flagged > 0 ? "Converted — \(flagged) bar\(flagged == 1 ? "" : "s") to double-check" : "Converted")
                    self.reviewPieceID = id
                    self.path.append(.userPiece(id))
                }
            case .failure(let e): self.showToast("Conversion failed: \(e.localizedDescription)")
            }
        }
    }

    private func addPiece(_ json: [String: Any], origin: String, source: String) -> Int? {
        guard let mei = json["mei"] as? String, !mei.isEmpty else { showToast("No playable line found"); return nil }
        let acc = (json["accomp_midi_b64"] as? String).flatMap { Data(base64Encoded: $0) }
        var meta = json
        meta["mei"] = nil; meta["accomp_midi_b64"] = nil
        let metaJSON = (try? JSONSerialization.data(withJSONObject: meta)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return user.addPiece(title: json["title"] as? String ?? "Untitled", composer: json["composer"] as? String ?? "",
                             origin: origin, sourcePath: source, mei: mei, accompaniment: acc, metaJSON: metaJSON)
    }

    func runBuilder(_ args: [String], label: String, done: @escaping @MainActor (Result<[String: Any], Error>) -> Void) {
        guard let uv = Self.uvPath else { done(.failure(NSError(domain: "FluteBook", code: 1, userInfo: [NSLocalizedDescriptionKey: "uv isn't installed"]))); return }
        conversion = label
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("fb-\(UUID().uuidString).json")
        let builder = builderURL
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: uv)
            p.arguments = ["run", "--project", builder.path, "python", "-m", "flutebook_builder.cli"] + args + ["--out", out.path]
            p.currentDirectoryURL = builder
            var env = ProcessInfo.processInfo.environment
            env["JAVA_TOOL_OPTIONS"] = "-Djava.awt.headless=true -Dapple.awt.UIElement=true"
            p.environment = env
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            var result: Result<[String: Any], Error>
            do {
                try p.run()
                p.waitUntilExit()
                let errText = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if p.terminationStatus == 0, let d = try? Data(contentsOf: out),
                   let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    let e = (obj["error"] as? String) ?? ""
                    if !e.isEmpty && (obj["mei"] as? String ?? "").isEmpty {
                        result = .failure(NSError(domain: "FluteBook", code: 3, userInfo: [NSLocalizedDescriptionKey: e]))
                    } else { result = .success(obj) }
                } else {
                    let last = errText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? "the converter stopped (\(p.terminationStatus))"
                    result = .failure(NSError(domain: "FluteBook", code: 2, userInfo: [NSLocalizedDescriptionKey: last]))
                }
            } catch { result = .failure(error) }
            try? FileManager.default.removeItem(at: out)
            await MainActor.run {
                self.conversion = nil
                done(result)
            }
        }
    }
}
