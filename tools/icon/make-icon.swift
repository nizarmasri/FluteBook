// make-icon.swift: draws the FluteBook app icon (an open book of flute music with a silver flute across it)
// and writes every size the macOS asset catalog needs. Pure CoreGraphics, no assets, so it is reproducible.
//
//   swift tools/icon/make-icon.swift app/FluteBookApp/Assets.xcassets/AppIcon.appiconset
//   swift tools/icon/make-icon.swift <dir> --preview      # also writes preview-<px>.png at every size
//
// Small sizes are drawn, not downscaled: at 16-32 px the notation is dropped and the flute gets fatter, at 64 px the
// notes go but the staff stays, so the icon reads as "book + flute" in the Dock, Finder lists and the menu bar alike.
import AppKit
import CoreGraphics
import Foundation

// MARK: - Helpers

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray,
               locations: stops.map(\.0))!
}

/// The macOS icon body: Apple's 824 pt rounded square on the 1024 pt grid, with continuous ("squircle") corners:
/// straight sides that ease into the corner instead of meeting a circular arc.
func squircle(center c: CGPoint, half: CGFloat, radius r: CGFloat = 185.4) -> CGPath {
    let minX = c.x - half, maxX = c.x + half, minY = c.y - half, maxY = c.y + half
    // one corner, in multiples of r measured from the corner along each edge
    let a: CGFloat = 1.52866483, b: CGFloat = 1.08849323, cc: CGFloat = 0.86840689, d: CGFloat = 0.66993427,
        e: CGFloat = 0.06549600, f: CGFloat = 0.63149399, g: CGFloat = 0.07491100, h: CGFloat = 0.37282392, i: CGFloat = 0.16905899
    // corner frames: origin at the corner, u along the incoming edge (towards the corner), v along the outgoing edge
    let corners: [(CGPoint, CGVector, CGVector)] = [
        (CGPoint(x: maxX, y: minY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1)),   // top right
        (CGPoint(x: maxX, y: maxY), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0)),  // bottom right
        (CGPoint(x: minX, y: maxY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1)),   // bottom left
        (CGPoint(x: minX, y: minY), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0)),    // top left
    ]
    let p = CGMutablePath()
    for (n, (o, u, v)) in corners.enumerated() {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {   // x along u (back from the corner), y along v
            CGPoint(x: o.x + u.dx * x * r + v.dx * y * r, y: o.y + u.dy * x * r + v.dy * y * r)
        }
        if n == 0 { p.move(to: pt(a, 0)) } else { p.addLine(to: pt(a, 0)) }
        p.addCurve(to: pt(d, e), control1: pt(b, 0), control2: pt(cc, 0))
        p.addLine(to: pt(f, g))
        p.addCurve(to: pt(g, f), control1: pt(h, i), control2: pt(i, h))
        p.addLine(to: pt(e, d))
        p.addCurve(to: pt(0, a), control1: pt(0, cc), control2: pt(0, b))
    }
    p.closeSubpath()
    return p
}

/// Drawing happens in a 1024-unit, top-left-origin space; shadows are specified in base space, so convert here.
struct Canvas {
    let ctx: CGContext
    let scale: CGFloat
    func shadow(dx: CGFloat, dy: CGFloat, blur: CGFloat, _ c: CGColor) {
        ctx.setShadow(offset: CGSize(width: dx * scale, height: -dy * scale), blur: blur * scale, color: c)
    }
}

// MARK: - Book

let spineX: CGFloat = 512
let pageHalf: CGFloat = 316          // spine to outer edge
let liftHeight: CGFloat = 36          // how much the pages rise from the spine to the outer edge

func lift(_ x: CGFloat) -> CGFloat {
    let u = min(1, abs(x - spineX) / pageHalf)
    return liftHeight * (1 - pow(1 - u, 2.2))
}

/// One page (side -1 = left, +1 = right) whose top/bottom edges follow the page lift.
func pagePath(side: CGFloat, outer: CGFloat, top: CGFloat, bottom: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let steps = 48
    for i in 0...steps {
        let x = spineX + side * outer * CGFloat(i) / CGFloat(steps)
        let pt = CGPoint(x: x, y: top - lift(x))
        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    for i in stride(from: steps, through: 0, by: -1) {
        let x = spineX + side * outer * CGFloat(i) / CGFloat(steps)
        p.addLine(to: CGPoint(x: x, y: bottom - lift(x)))
    }
    p.closeSubpath()
    return p
}

func drawBook(_ cv: Canvas, detail: Int) {
    let ctx = cv.ctx
    let top: CGFloat = 300, bottom: CGFloat = 744

    // cover (with the book's shadow on the background), then the page block, then the open pages
    ctx.saveGState()
    cv.shadow(dx: 0, dy: 20, blur: 34, color(0x02201D, 0.45))
    ctx.setFillColor(color(0x0A3633))
    for side: CGFloat in [-1, 1] { ctx.addPath(pagePath(side: side, outer: pageHalf + 18, top: top + 12, bottom: bottom + 32)) }
    ctx.fillPath()
    ctx.restoreGState()

    for (inset, offset, fill) in [(CGFloat(10), CGFloat(20), color(0xC9BC9F)), (5, 10, color(0xE4DAC4))] {
        ctx.setFillColor(fill)
        for side: CGFloat in [-1, 1] { ctx.addPath(pagePath(side: side, outer: pageHalf + inset, top: top + offset / 2, bottom: bottom + offset)) }
        ctx.fillPath()
    }

    for side: CGFloat in [-1, 1] {
        let page = pagePath(side: side, outer: pageHalf, top: top, bottom: bottom)
        ctx.saveGState()
        ctx.addPath(page); ctx.clip()
        ctx.drawLinearGradient(gradient([(0, color(0xFFFDF8)), (1, color(0xF1EBDC))]),
                               start: CGPoint(x: 0, y: top - liftHeight), end: CGPoint(x: 0, y: bottom), options: [])
        // gutter shadow at the spine, a little shade on the outer edge
        ctx.drawLinearGradient(gradient([(0, color(0x5C4A2A, 0.26)), (1, color(0x5C4A2A, 0))]),
                               start: CGPoint(x: spineX, y: 0), end: CGPoint(x: spineX + side * 78, y: 0), options: [])
        ctx.drawLinearGradient(gradient([(0, color(0x5C4A2A, 0)), (1, color(0x5C4A2A, 0.10))]),
                               start: CGPoint(x: spineX + side * (pageHalf - 50), y: 0), end: CGPoint(x: spineX + side * pageHalf, y: 0), options: [])
        ctx.restoreGState()
    }
    // the spine crease
    ctx.setStrokeColor(color(0x8A7650, 0.55)); ctx.setLineWidth(3)
    ctx.move(to: CGPoint(x: spineX, y: top + 2)); ctx.addLine(to: CGPoint(x: spineX, y: bottom - 2)); ctx.strokePath()

    guard detail >= 1 else { return }
    drawMusic(cv, detail: detail)
}

// MARK: - Notation

struct Staff { let side: CGFloat; let firstLine: CGFloat; let from: CGFloat; let to: CGFloat }

let staves = [
    Staff(side: -1, firstLine: 360, from: 484, to: 228),
    Staff(side: -1, firstLine: 536, from: 484, to: 228),
    Staff(side: 1, firstLine: 360, from: 540, to: 796),
    Staff(side: 1, firstLine: 536, from: 540, to: 796),
]
let lineGap: CGFloat = 24

func staffY(_ firstLine: CGFloat, step: CGFloat, x: CGFloat) -> CGFloat {
    // step 0 = top line, 1 = first space, 2 = second line, ... 8 = bottom line
    firstLine + step * lineGap / 2 - lift(x)
}

func drawMusic(_ cv: Canvas, detail: Int) {
    let ctx = cv.ctx
    let ink = color(0x1B2426)
    ctx.setStrokeColor(color(0x6E7B79, detail >= 2 ? 0.85 : 0.7))
    ctx.setLineWidth(detail >= 2 ? 3 : 6)
    ctx.setLineCap(.round)
    for s in staves {
        for line in 0..<5 {
            let steps = 32
            for i in 0...steps {
                let x = s.from + (s.to - s.from) * CGFloat(i) / CGFloat(steps)
                let pt = CGPoint(x: x, y: staffY(s.firstLine, step: CGFloat(line * 2), x: x))
                if i == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
            }
        }
        ctx.strokePath()
    }
    guard detail >= 2 else { return }

    func head(_ x: CGFloat, _ y: CGFloat, filled: Bool) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: y); ctx.rotate(by: -0.38)
        let r = CGRect(x: -15.5, y: -11, width: 31, height: 22)
        ctx.setFillColor(ink); ctx.fillEllipse(in: r)
        if !filled {
            ctx.setFillColor(color(0xFBF8F0))
            ctx.fillEllipse(in: CGRect(x: -11, y: -5.5, width: 22, height: 11))
        }
        ctx.restoreGState()
    }
    func stem(_ x: CGFloat, _ y: CGFloat, up: Bool, length: CGFloat = 74) -> CGPoint {
        let sx = up ? x + 13.5 : x - 13.5
        let y0 = up ? y - 4 : y + 4
        let end = CGPoint(x: sx, y: up ? y0 - length : y0 + length)
        ctx.setStrokeColor(ink); ctx.setLineWidth(4.5); ctx.setLineCap(.butt)
        ctx.move(to: CGPoint(x: sx, y: y0)); ctx.addLine(to: end); ctx.strokePath()
        return end
    }
    func beam(_ a: CGPoint, _ b: CGPoint, down: Bool) {
        let t: CGFloat = 12
        let dir: CGFloat = down ? -1 : 1
        let path = CGMutablePath()
        path.move(to: CGPoint(x: a.x - 2.25, y: a.y)); path.addLine(to: CGPoint(x: b.x + 2.25, y: b.y))
        path.addLine(to: CGPoint(x: b.x + 2.25, y: b.y + t * dir)); path.addLine(to: CGPoint(x: a.x - 2.25, y: a.y + t * dir))
        path.closeSubpath()
        ctx.setFillColor(ink); ctx.addPath(path); ctx.fillPath()
    }

    // left page, upper staff: a beamed pair, a quarter, a half note (stems up)
    let l = staves[0]
    let n1 = CGPoint(x: 268, y: staffY(l.firstLine, step: 5, x: 268))
    let n2 = CGPoint(x: 326, y: staffY(l.firstLine, step: 3, x: 326))
    head(n1.x, n1.y, filled: true); head(n2.x, n2.y, filled: true)
    beam(stem(n1.x, n1.y, up: true), stem(n2.x, n2.y, up: true, length: 66), down: false)
    let n3 = CGPoint(x: 392, y: staffY(l.firstLine, step: 2, x: 392))
    head(n3.x, n3.y, filled: true); _ = stem(n3.x, n3.y, up: true)
    let n4 = CGPoint(x: 452, y: staffY(l.firstLine, step: 4, x: 452))
    head(n4.x, n4.y, filled: false); _ = stem(n4.x, n4.y, up: true)

    // right page, lower staff: a rising beamed run of three (stems down, clear of the flute above)
    let r = staves[3]
    var ends: [CGPoint] = []
    for (x, step) in [(CGFloat(640), CGFloat(3)), (690, 2), (740, 1)] {
        let y = staffY(r.firstLine, step: step, x: x)
        head(x, y, filled: true)
        ends.append(stem(x, y, up: false, length: 70))
    }
    beam(ends[0], ends[2], down: true)
}

// MARK: - Flute

/// The flute runs from off the bottom-left corner (foot) to the crown at the upper right. Drawn in local
/// coordinates: x along the tube from the foot (0) to the crown (length), y across it (negative = lit side).
func drawFlute(_ cv: Canvas, detail: Int) {
    let ctx = cv.ctx
    let crown = CGPoint(x: 852, y: 322)
    let angle: CGFloat = -35 * .pi / 180
    let length: CGFloat = 1010
    let d: CGFloat = detail == 0 ? 150 : (detail == 1 ? 118 : 100)     // tube diameter
    let k: CGFloat = detail == 0 ? 116 : (detail == 1 ? 92 : 80)        // key cup diameter
    let r = d / 2

    ctx.saveGState()
    ctx.translateBy(x: crown.x - cos(angle) * length, y: crown.y - sin(angle) * length)
    ctx.rotate(by: angle)

    let tube = CGRect(x: 0, y: -r, width: length - 26, height: d)
    let crownRect = CGRect(x: length - 30, y: -r * 1.06, width: 34, height: d * 1.06)
    let plateCenter = length - 122
    let plateRect = CGRect(x: plateCenter - 54, y: -r * 1.28, width: 108, height: d * 1.28)
    let plate = CGPath(roundedRect: plateRect, cornerWidth: 46, cornerHeight: 46, transform: nil)

    // cast shadow on the page
    ctx.saveGState()
    let silhouette = CGMutablePath()
    silhouette.addRect(tube)
    silhouette.addPath(CGPath(roundedRect: crownRect, cornerWidth: 14, cornerHeight: 14, transform: nil))
    silhouette.addPath(plate)
    cv.shadow(dx: 16, dy: 26, blur: 22, color(0x0B1A1A, 0.42))
    ctx.setFillColor(color(0x6B767E)); ctx.addPath(silhouette); ctx.fillPath()
    ctx.restoreGState()

    // silver tube: lit from the upper left, dark lower edge so it stands out on cream paper
    let silver = gradient([(0, color(0x7E8A93)), (0.12, color(0xD9E0E5)), (0.26, color(0xFAFCFD)), (0.44, color(0xD3DAE0)),
                           (0.70, color(0x9AA5AE)), (0.88, color(0x6A757E)), (1, color(0x4B555D))])
    func tubeFill(_ rect: CGRect, path: CGPath? = nil) {
        ctx.saveGState()
        ctx.addPath(path ?? CGPath(rect: rect, transform: nil)); ctx.clip()
        ctx.drawLinearGradient(silver, start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.maxY), options: [])
        ctx.restoreGState()
    }
    tubeFill(tube)
    tubeFill(crownRect, path: CGPath(roundedRect: crownRect, cornerWidth: 14, cornerHeight: 14, transform: nil))
    // rings: head joint and the crown's seam
    for (x, w) in [(length - 300, CGFloat(18)), (length - 38, 8)] {
        let ring = CGRect(x: x, y: -r * 1.04, width: w, height: d * 1.04)
        tubeFill(ring)
        ctx.setStrokeColor(color(0x3E474E, 0.55)); ctx.setLineWidth(2.5)
        ctx.stroke(ring.insetBy(dx: 0, dy: 1.5))
    }

    // lip plate with the embouchure hole
    ctx.saveGState()
    cv.shadow(dx: 3, dy: 5, blur: 8, color(0x0B1A1A, 0.35))
    ctx.addPath(plate); ctx.setFillColor(color(0xC9D1D7)); ctx.fillPath()
    ctx.restoreGState()
    tubeFill(plateRect, path: plate)
    ctx.setStrokeColor(color(0x46515A, 0.6)); ctx.setLineWidth(2.5); ctx.addPath(plate); ctx.strokePath()
    let hole = CGRect(x: plateCenter - 21, y: -d * 0.27, width: 42, height: d * 0.54)
    ctx.saveGState()
    ctx.addEllipse(in: hole); ctx.clip()
    ctx.drawLinearGradient(gradient([(0, color(0x0E1316)), (0.7, color(0x2C353B)), (1, color(0x55606A))]),
                           start: CGPoint(x: 0, y: hole.minY), end: CGPoint(x: 0, y: hole.maxY), options: [])
    ctx.restoreGState()

    // key cups: big, open-hole, each with a rim, a dished pad and a dark centre hole
    let keyCount = detail == 0 ? 3 : (detail == 1 ? 4 : 6)
    let gap: CGFloat = detail == 0 ? 150 : (detail == 1 ? 118 : 94)
    let firstKey = length - 400
    var keyXs: [CGFloat] = []
    for i in 0..<keyCount { keyXs.append(firstKey - CGFloat(i) * gap) }

    if detail >= 2 {
        // the rod (axle) along the far side, with an arm to each cup
        let rodY = r * 0.80
        let rod = CGRect(x: keyXs.last! - 30, y: rodY - 7, width: keyXs.first! - keyXs.last! + 60, height: 14)
        ctx.saveGState()
        cv.shadow(dx: 2, dy: 3, blur: 4, color(0x0B1A1A, 0.35))
        ctx.setFillColor(color(0x8C979F)); ctx.fill(rod)
        ctx.restoreGState()
        ctx.saveGState(); ctx.clip(to: rod)
        ctx.drawLinearGradient(gradient([(0, color(0xF2F5F7)), (0.5, color(0xB4BEC5)), (1, color(0x5D6870))]),
                               start: CGPoint(x: 0, y: rod.minY), end: CGPoint(x: 0, y: rod.maxY), options: [])
        ctx.restoreGState()
        for x in keyXs {
            let arm = CGRect(x: x - 7, y: 0, width: 14, height: rodY)
            ctx.saveGState(); ctx.clip(to: arm)
            ctx.drawLinearGradient(gradient([(0, color(0xE6EBEF)), (1, color(0x8A959D))]),
                                   start: CGPoint(x: arm.minX, y: 0), end: CGPoint(x: arm.maxX, y: 0), options: [])
            ctx.restoreGState()
        }
    }

    for x in keyXs {
        let cup = CGRect(x: x - k / 2, y: -k / 2 - d * 0.03, width: k, height: k)
        ctx.saveGState()
        cv.shadow(dx: 3, dy: 6, blur: 9, color(0x0B1A1A, 0.45))
        ctx.setFillColor(color(0xB9C3CA)); ctx.fillEllipse(in: cup)
        ctx.restoreGState()
        // rim: bright upper-left, dark lower-right
        ctx.saveGState(); ctx.addEllipse(in: cup); ctx.clip()
        ctx.drawLinearGradient(gradient([(0, color(0xFFFFFF)), (0.45, color(0xCDD5DB)), (1, color(0x56616A))]),
                               start: CGPoint(x: cup.minX, y: cup.minY), end: CGPoint(x: cup.maxX, y: cup.maxY), options: [])
        ctx.restoreGState()
        // dished inner ring (reversed light = concave)
        let dish = cup.insetBy(dx: k * 0.13, dy: k * 0.13)
        ctx.saveGState(); ctx.addEllipse(in: dish); ctx.clip()
        ctx.drawLinearGradient(gradient([(0, color(0x707B84)), (0.55, color(0xC3CBD1)), (1, color(0xF4F7F9))]),
                               start: CGPoint(x: dish.minX, y: dish.minY), end: CGPoint(x: dish.maxX, y: dish.maxY), options: [])
        ctx.restoreGState()
        // the open hole
        let holeR = k * (detail == 0 ? 0.20 : 0.17)
        let h = CGRect(x: cup.midX - holeR, y: cup.midY - holeR, width: holeR * 2, height: holeR * 2)
        ctx.saveGState(); ctx.addEllipse(in: h); ctx.clip()
        ctx.drawLinearGradient(gradient([(0, color(0x0C1114)), (1, color(0x3A444B))]),
                               start: CGPoint(x: h.minX, y: h.minY), end: CGPoint(x: h.maxX, y: h.maxY), options: [])
        ctx.restoreGState()
        ctx.setStrokeColor(color(0x39434A, 0.5)); ctx.setLineWidth(2); ctx.strokeEllipse(in: cup.insetBy(dx: 1, dy: 1))
    }
    ctx.restoreGState()
}

// MARK: - Icon

func drawIcon(_ cv: Canvas, detail: Int) {
    let ctx = cv.ctx
    let body = squircle(center: CGPoint(x: 512, y: 512), half: 412)

    // drop shadow of the icon body (Apple's macOS template: soft, slightly below)
    ctx.saveGState()
    cv.shadow(dx: 0, dy: 10, blur: 24, color(0x000000, 0.32))
    ctx.addPath(body); ctx.setFillColor(color(0x0F766E)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(body); ctx.clip()
    ctx.drawLinearGradient(gradient([(0, color(0x1AA595)), (0.55, color(0x0F7A71)), (1, color(0x0A524C))]),
                           start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    ctx.drawRadialGradient(gradient([(0, color(0xFFFFFF, 0.20)), (1, color(0xFFFFFF, 0))]),
                           startCenter: CGPoint(x: 360, y: 150), startRadius: 0,
                           endCenter: CGPoint(x: 360, y: 150), endRadius: 620, options: [])
    drawBook(cv, detail: detail)
    drawFlute(cv, detail: detail)
    // a faint inner edge so the icon holds its shape on dark backgrounds
    ctx.addPath(body); ctx.setStrokeColor(color(0xFFFFFF, 0.10)); ctx.setLineWidth(4); ctx.strokePath()
    ctx.restoreGState()
}

func render(px: Int) -> CGImage {
    let detail = px <= 32 ? 0 : (px <= 64 ? 1 : 2)
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setShouldAntialias(true); ctx.setAllowsAntialiasing(true); ctx.interpolationQuality = .high
    let s = CGFloat(px) / 1024
    ctx.translateBy(x: 0, y: CGFloat(px)); ctx.scaleBy(x: s, y: -s)
    drawIcon(Canvas(ctx: ctx, scale: s), detail: detail)
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: image.width, height: image.height)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

// MARK: - Main

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: make-icon.swift <AppIcon.appiconset> [--preview]\n".data(using: .utf8)!); exit(1)
}
let out = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let files: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256), ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
var cache: [Int: CGImage] = [:]
for (name, px) in files {
    let img = cache[px] ?? render(px: px)
    cache[px] = img
    writePNG(img, to: out.appendingPathComponent(name))
}
if args.contains("--preview") {
    for (px, img) in cache { writePNG(img, to: out.appendingPathComponent("preview-\(px).png")) }
}
print("wrote \(files.count) icons to \(out.path)")
