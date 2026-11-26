// svgrender <in.svg> <out.png|out.pdf> [dpi]
// Offscreen WebKit rasterizer: no window, no Dock icon, never activates (safe while the user works).
import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: svgrender in.svg out.(png|pdf) [dpi]"); exit(2) }
let input = URL(fileURLWithPath: args[1]), output = URL(fileURLWithPath: args[2])
let dpi = args.count > 3 ? Double(args[3]) ?? 300 : 300

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

final class Renderer: NSObject, WKNavigationDelegate {
    let web: WKWebView
    var size = CGSize.zero
    init(svg: String) {
        // Read intrinsic size (Verovio writes width="945px" height="1337px").
        func px(_ attr: String) -> Double {
            guard let r = svg.range(of: "\(attr)=\"([0-9.]+)px\"", options: .regularExpression) else { return 0 }
            return Double(svg[r].filter { "0123456789.".contains($0) }) ?? 0
        }
        size = CGSize(width: px("width"), height: px("height"))
        web = WKWebView(frame: CGRect(origin: .zero, size: size))
        super.init()
        web.navigationDelegate = self
        let html = "<html><head><style>html,body{margin:0;padding:0;background:#fff}</style></head><body>\(svg)</body></html>"
        web.loadHTMLString(html, baseURL: nil)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if output.pathExtension.lowercased() == "pdf" {
            let cfg = WKPDFConfiguration(); cfg.rect = CGRect(origin: .zero, size: size)
            webView.createPDF(configuration: cfg) { result in
                if case .success(let data) = result { try? data.write(to: output); print("pdf \(Int(self.size.width))x\(Int(self.size.height))"); exit(0) }
                exit(1)
            }
        } else {
            let cfg = WKSnapshotConfiguration()
            cfg.rect = CGRect(origin: .zero, size: size)
            cfg.snapshotWidth = NSNumber(value: size.width * dpi / 96.0)
            webView.takeSnapshot(with: cfg) { image, _ in
                guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
                try? png.write(to: output); print("png \(rep.pixelsWide)x\(rep.pixelsHigh)"); exit(0)
            }
        }
    }
}

let svg = (try? String(contentsOf: input, encoding: .utf8)) ?? ""
let r = Renderer(svg: svg)
DispatchQueue.main.asyncAfter(deadline: .now() + 30) { print("timeout"); exit(3) }
withExtendedLifetime(r) { app.run() }
