import SwiftUI

/// One source of truth for the visual system: warm paper, one calm teal accent, an 8-pt grid.
enum DS {
    static let accent = Color(light: 0x0F766E, dark: 0x2DD4BF)
    static let paper = Color(light: 0xFAF8F3, dark: 0x111214)
    static let card = Color(light: 0xFFFFFF, dark: 0x1B1C1F)
    static let ink = Color(light: 0x1D1D1F, dark: 0xE7E5E0)
    static let muted = Color(light: 0x6E6B66, dark: 0x9A978F)
    static let hairline = Color(light: 0xE6E2D9, dark: 0x2A2B2F)

    enum Space { static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 16, l: CGFloat = 24, xl: CGFloat = 32, xxl: CGFloat = 48 }
    enum Radius { static let s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 18 }

    static func title(_ size: CGFloat = 28) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
    static let body = Font.system(size: 14)
    static let caption = Font.system(size: 12)
    static let motion = Animation.easeInOut(duration: 0.2)

    /// Category -> SF Symbol, kept quiet and consistent.
    static func symbol(for category: String) -> String {
        switch category {
        case "Flute Repertoire": return "music.note"
        case "Études & Exercises": return "metronome"
        case "Classical": return "building.columns"
        case "Folk & Trad": return "leaf"
        case "Christmas": return "snowflake"
        case "Hymns & Sacred": return "bell"
        case "Film & TV": return "film"
        case "Video Games": return "gamecontroller"
        case "Anime": return "sparkles"
        case "Jazz & Ragtime": return "music.quarternote.3"
        case "Pop & Rock": return "guitars"
        default: return "circle.grid.2x2"
        }
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Difficulty as five small dots: quiet, scannable.
struct DifficultyDots: View {
    let level: Int?
    var body: some View {
        if let level {
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { i in
                    Circle().fill(i <= level ? DS.accent : DS.hairline).frame(width: 5, height: 5)
                }
            }
            .accessibilityLabel("Difficulty \(level) of 5")
        }
    }
}

func formatDuration(_ s: Double?) -> String {
    guard let s, s > 0 else { return "" }
    let m = Int(s) / 60, r = Int(s) % 60
    return m > 0 ? "\(m):\(String(format: "%02d", r))" : "0:\(String(format: "%02d", r))"
}
