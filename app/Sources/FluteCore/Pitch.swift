import Foundation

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

    /// Flute written range (with B foot) and the comfortable range.
    public static let fluteRange = 59...96      // B3 ... C7
    public static let fluteSweetRange = 62...93 // D4 ... A6
}
