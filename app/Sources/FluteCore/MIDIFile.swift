import Foundation

/// Minimal Standard MIDI File reader: note on/off events with absolute times in milliseconds.
public struct MIDIFile: Sendable {
    public struct NoteEvent: Equatable, Sendable {
        public var ms: Double, quarters: Double, channel: UInt8, note: UInt8, velocity: UInt8, on: Bool
    }
    public struct ProgramChange: Equatable, Sendable { public var ms: Double, channel: UInt8, program: UInt8 }
    public var notes: [NoteEvent] = []
    public var programs: [ProgramChange] = []
    public var durationMs: Double = 0

    public init(data: Data) throws {
        let b = [UInt8](data)
        var p = 0
        func u32() throws -> UInt32 { guard p + 4 <= b.count else { throw err("eof") }; defer { p += 4 }
            return UInt32(b[p]) << 24 | UInt32(b[p+1]) << 16 | UInt32(b[p+2]) << 8 | UInt32(b[p+3]) }
        func u16() throws -> UInt16 { guard p + 2 <= b.count else { throw err("eof") }; defer { p += 2 }
            return UInt16(b[p]) << 8 | UInt16(b[p+1]) }
        func err(_ s: String) -> NSError { NSError(domain: "MIDIFile", code: 1, userInfo: [NSLocalizedDescriptionKey: s]) }
        guard b.count >= 14, String(bytes: b[0..<4], encoding: .ascii) == "MThd" else { throw err("not a MIDI file") }
        p = 4
        let hlen = Int(try u32()); let start = p
        _ = try u16(); let ntracks = Int(try u16()); let division = Int(try u16())
        p = start + hlen
        guard division & 0x8000 == 0, division > 0 else { throw err("SMPTE time not supported") }
        // Collect raw events with ticks, then convert using the tempo map.
        struct Raw { var tick: Int; var kind: Int; var a: UInt8; var b: UInt8; var c: UInt8; var tempo: Int }
        var raws: [Raw] = []
        for _ in 0..<ntracks {
            guard p + 8 <= b.count, String(bytes: b[p..<p+4], encoding: .ascii) == "MTrk" else { break }
            p += 4
            let len = Int(try u32()); let end = min(b.count, p + len)
            var tick = 0; var running: UInt8 = 0
            func vlq() -> Int { var v = 0; while p < end { let c = b[p]; p += 1; v = (v << 7) | Int(c & 0x7F); if c & 0x80 == 0 { break } }; return v }
            while p < end {
                tick += vlq()
                guard p < end else { break }
                var status = b[p]
                if status & 0x80 != 0 { p += 1; if status < 0xF0 { running = status } } else { status = running }
                switch status & 0xF0 {
                case 0x80, 0x90:
                    guard p + 1 < end else { p = end; break }
                    let n = b[p], v = b[p+1]; p += 2
                    raws.append(Raw(tick: tick, kind: (status & 0xF0 == 0x90 && v > 0) ? 1 : 0, a: status & 0x0F, b: n, c: v, tempo: 0))
                case 0xC0:
                    guard p < end else { break }
                    raws.append(Raw(tick: tick, kind: 2, a: status & 0x0F, b: b[p], c: 0, tempo: 0)); p += 1
                case 0xD0: p += 1
                case 0xA0, 0xB0, 0xE0: p += 2
                case 0xF0:
                    if status == 0xFF {
                        guard p < end else { break }
                        let type = b[p]; p += 1; let l = vlq()
                        if type == 0x51, l == 3, p + 2 < end {
                            raws.append(Raw(tick: tick, kind: 3, a: 0, b: 0, c: 0, tempo: Int(b[p]) << 16 | Int(b[p+1]) << 8 | Int(b[p+2])))
                        }
                        p += l
                    } else { let l = vlq(); p += l }
                default: p += 1
                }
            }
            p = end
        }
        raws.sort { $0.tick != $1.tick ? $0.tick < $1.tick : ($0.kind == 3 ? 0 : 1) < ($1.kind == 3 ? 0 : 1) }
        var usPerQ = 500_000.0, lastTick = 0, lastMs = 0.0
        for r in raws {
            let ms = lastMs + Double(r.tick - lastTick) * usPerQ / Double(division) / 1000
            lastTick = r.tick; lastMs = ms
            switch r.kind {
            case 3: usPerQ = Double(r.tempo)
            case 2: programs.append(ProgramChange(ms: ms, channel: r.a, program: r.b))
            default: notes.append(NoteEvent(ms: ms, quarters: Double(r.tick) / Double(division), channel: r.a, note: r.b, velocity: r.c, on: r.kind == 1))
            }
            durationMs = max(durationMs, ms)
        }
    }
}
