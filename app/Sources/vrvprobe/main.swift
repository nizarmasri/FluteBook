import Foundation
import FluteEngine

let args = CommandLine.arguments
let engine = NotationEngine()
print("Verovio", engine.version)
guard args.count > 1, let data = try? String(contentsOfFile: args[1], encoding: .utf8) else { exit(0) }
var t = Date()
engine.setOptions(["pageWidth": 2100, "pageHeight": 2970, "scale": 45, "adjustPageHeight": false])
let ok = engine.load(data)
print("load ok=\(ok) pages=\(engine.pageCount) \(Int(Date().timeIntervalSince(t)*1000)) ms")
t = Date(); let svg = engine.svg(page: 1); print("svg p1 \(svg.count) chars \(Int(Date().timeIntervalSince(t)*1000)) ms")
t = Date(); let tm = engine.timemapJSON(); print("timemap \(tm.count) chars \(Int(Date().timeIntervalSince(t)*1000)) ms")
t = Date(); let midi = engine.midiBase64(); print("midi \(midi.count) b64 chars \(Int(Date().timeIntervalSince(t)*1000)) ms")
