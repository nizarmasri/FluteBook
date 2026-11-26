// svg2png <in.svg> <out.png> [dpi]: rasterize an SVG with the system's native SVG support (WebKit-free).
import AppKit

let args = CommandLine.arguments
guard args.count >= 3, let img = NSImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    FileHandle.standardError.write("usage: svg2png in.svg out.png [dpi] (or image failed to load)\n".data(using: .utf8)!); exit(1)
}
let dpi = args.count > 3 ? Double(args[3]) ?? 300 : 300
// Verovio SVG sizes are in px at 96 dpi-ish CSS units; scale to requested dpi.
let scale = dpi / 72.0
let w = Int(img.size.width * scale), h = Int(img.size.height * scale)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("\(w)x\(h)")
