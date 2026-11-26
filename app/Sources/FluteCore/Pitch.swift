import Foundation

/// How note names are written: C D E (letters) or Do Re Mi (Latin / fixed do).
public enum NoteNaming: String, Sendable { case letters, latin }

/// MIDI pitch helpers. Concert pitch, A4 = 440 Hz unless tuned.
public enum Pitch {
    public static let sharpNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    public static let flatNames = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]

    public static func frequency(midi: Double, a4: Double = 440) -> Double { a4 * pow(2, (midi - 69) / 12) }
    public static func midi(frequency f: Double, a4: Double = 440) -> Double { 69 + 12 * log2(f / a4) }

    /// "C5", "F♯4" (flats when preferFlats).
    public static func name(_ midi: Int, preferFlats: Bool = false) -> String {
        let pc = ((midi % 12) + 12) % 12
        return (preferFlats ? flatNames : sharpNames)[pc] + String(midi / 12 - 1)
    }

    public static let latinSharpNames = ["Do", "Do♯", "Re", "Re♯", "Mi", "Fa", "Fa♯", "Sol", "Sol♯", "La", "La♯", "Si"]
    public static let latinFlatNames = ["Do", "Re♭", "Re", "Mi♭", "Mi", "Fa", "Sol♭", "Sol", "La♭", "La", "Si♭", "Si"]

    /// "F♯4" or, with Latin naming, "Fa♯4" (octave numbers stay scientific: middle C is C4 / Do4).
    public static func name(_ midi: Int, preferFlats: Bool = false, naming: NoteNaming) -> String {
        guard naming == .latin else { return name(midi, preferFlats: preferFlats) }
        let pc = ((midi % 12) + 12) % 12
        return (preferFlats ? latinFlatNames : latinSharpNames)[pc] + String(midi / 12 - 1)
    }

    /// A key as the library writes it ("Bb major", "F# minor", "D mixolydian") for display:
    /// "B♭ major" / "Si♭ major". Anything that doesn't start with a note name is returned unchanged.
    public static func keyName(_ key: String, naming: NoteNaming) -> String {
        let c = Array(key)
        guard let first = c.first, "ABCDEFG".contains(first) else { return key }
        var i = 1, acc = ""
        if i < c.count, "#♯".contains(c[i]) { acc = "♯"; i += 1 }
        else if i < c.count, "b♭".contains(c[i]), i + 1 == c.count || c[i + 1] == " " { acc = "♭"; i += 1 }
        guard i == c.count || c[i] == " " else { return key }
        let latin: [Character: String] = ["C": "Do", "D": "Re", "E": "Mi", "F": "Fa", "G": "Sol", "A": "La", "B": "Si"]
        return (naming == .latin ? latin[first]! : String(first)) + acc + String(c[i...])
    }

    /// Flute written range (with B foot) and the comfortable range.
    public static let fluteRange = 59...96      // B3 ... C7
    public static let fluteSweetRange = 62...93 // D4 ... A6
}
