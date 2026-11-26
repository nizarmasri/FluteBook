import FluteCore
import SwiftUI

/// Boehm-system fingerings (Woodwind Fingering Guide basic chart), keyed by sounding MIDI note.
struct Fingerings {
    struct Alternate: Decodable, Hashable { let keys: [String]; let note: String }
    struct Entry: Decodable { let midi: Int; let primary: [String]; let alternates: [Alternate] }
    private struct File: Decodable { let source: String; let notes: [Entry] }

    let byMidi: [Int: Entry]
    let source: String

    static let shared: Fingerings = {
        guard let url = Bundle.main.url(forResource: "fingerings", withExtension: "json"),
              let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: data) else {
            return Fingerings(byMidi: [:], source: "")
        }
        return Fingerings(byMidi: Dictionary(uniqueKeysWithValues: f.notes.map { ($0.midi, $0) }), source: f.source)
    }()

    func entry(_ midi: Int) -> Entry? { byMidi[midi] }

    static func describe(_ note: String) -> String {
        note.replacingOccurrences(of: "Basic, use in passages without B 4 or B 5.", with: "Thumb B♭ (when there's no B nearby)")
            .replacingOccurrences(of: "Trill fingering with ", with: "Trill to ")
            .replacingOccurrences(of: "Basic with B-foot.", with: "With B foot (gizmo)")
            .replacingOccurrences(of: "Alternate (fourth-octave chart)", with: "Alternate")
    }
}

/// A compact flute key diagram, laid out left to right like a fingering chart:
/// thumb · L1 L2 L3 · G♯ │ R1 R2 R3 · E♭ · foot.
struct FluteKeysView: View {
    let keys: Set<String>
    var scale: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            let s = scale
            let mid = size.height / 2
            let ink = GraphicsContext.Shading.color(DS.ink)
            func key(_ name: String, _ path: Path) {
                if keys.contains(name) { ctx.fill(path, with: ink) }
                ctx.stroke(path, with: ink, lineWidth: 1.2 * s)
            }
            func circle(_ name: String, x: CGFloat, r: CGFloat = 9) {
                key(name, Path(ellipseIn: CGRect(x: x * s - r * s, y: mid - r * s, width: 2 * r * s, height: 2 * r * s)))
            }
            func oval(_ name: String, x: CGFloat, y: CGFloat, w: CGFloat = 9, h: CGFloat = 6) {
                key(name, Path(roundedRect: CGRect(x: (x - w / 2) * s, y: mid + (y - h / 2) * s, width: w * s, height: h * s), cornerRadius: h / 2 * s))
            }
            // thumb: B key, with the B♭ lever above it
            oval("LT", x: 10, y: 4, w: 10, h: 12)
            oval("LTb", x: 10, y: -9, w: 8, h: 5)
            if keys.contains("LTb") { ctx.fill(Path(roundedRect: CGRect(x: 5 * s, y: mid - 2 * s, width: 10 * s, height: 12 * s), cornerRadius: 5 * s), with: ink) }
            circle("L1", x: 34); circle("L2", x: 57); circle("L3", x: 80)
            oval("Gs", x: 97, y: 11)
            // divider between the hands
            ctx.stroke(Path { p in p.move(to: CGPoint(x: 110 * s, y: mid - 12 * s)); p.addLine(to: CGPoint(x: 110 * s, y: mid + 12 * s)) },
                       with: .color(DS.muted.opacity(0.5)), lineWidth: 1 * s)
            oval("RBb", x: 121, y: -12)
            circle("R1", x: 132); circle("R2", x: 155); circle("R3", x: 178)
            oval("T1", x: 143.5, y: -15, w: 7, h: 5)
            oval("T2", x: 166.5, y: -15, w: 7, h: 5)
            oval("Ds", x: 196, y: 10)
            // foot joint
            oval("Cs", x: 214, y: -7, w: 10, h: 6)
            oval("C", x: 214, y: 5, w: 10, h: 6)
            oval("B", x: 228, y: 5, w: 10, h: 6)
            oval("Gz", x: 228, y: -7, w: 6, h: 5)
        }
        .frame(width: 240 * scale, height: 44 * scale)
        .accessibilityLabel("Fingering: " + (keys.isEmpty ? "all keys open" : keys.sorted().joined(separator: ", ")))
    }
}

struct FingeringPanel: View {
    @Environment(AppModel.self) private var app
    let midi: Int?
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Fingering").font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.muted).textCase(.uppercase)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(.plain).foregroundStyle(DS.muted).accessibilityLabel("Hide fingering")
            }
            if let midi {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    let n = app.settings.noteNaming
                    Text(Pitch.name(midi, preferFlats: false, naming: n)).font(DS.title(30)).foregroundStyle(DS.ink)
                    if Pitch.name(midi, preferFlats: true, naming: n) != Pitch.name(midi, preferFlats: false, naming: n) {
                        Text("/ " + Pitch.name(midi, preferFlats: true, naming: n)).font(.system(size: 15)).foregroundStyle(DS.muted)
                    }
                }
                if let e = Fingerings.shared.entry(midi) {
                    FluteKeysView(keys: Set(e.primary), scale: 1.05)
                    HStack {
                        Text("Left hand").frame(width: 115 * 1.05, alignment: .center)
                        Text("Right hand").frame(width: 125 * 1.05, alignment: .leading)
                    }
                    .font(.system(size: 10)).foregroundStyle(DS.muted)
                    ForEach(e.alternates, id: \.self) { alt in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Fingerings.describe(alt.note)).font(DS.caption).foregroundStyle(DS.muted)
                            FluteKeysView(keys: Set(alt.keys), scale: 0.8)
                        }
                    }
                } else {
                    Text(Pitch.fluteRange.contains(midi) ? "No chart entry for this note." : "Outside the flute's range.")
                        .font(DS.caption).foregroundStyle(DS.muted)
                }
            } else {
                Text("Click a note to see how to finger it.").font(DS.caption).foregroundStyle(DS.muted)
            }
        }
        .padding(14)
        .frame(width: 284)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.l))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.l).stroke(DS.hairline))
    }
}
