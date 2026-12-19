import SwiftUI

/// The Marquee look (redesign "B", 1.4): Space Grotesk titles, amber for anything you can book,
/// posters up front. Every colour follows the iPhone's Light/Dark setting: a near-black ground
/// in dark, a warm off-white one in light.
enum Theme {
    static let ground = Color(light: 0xF6F4EF, dark: 0x0E0E10)
    /// Cards and chips on the ground.
    static let surface = Color(light: 0xFFFFFF, dark: 0x1A1A1F)
    static let ink = Color(light: 0x16151A, dark: 0xF2EFE8)
    static let secondary = Color(light: 0x6B675E, dark: 0xA8A49A)
    static let rule = Color(light: 0xE4E0D6, dark: 0x2C2C33)
    /// Amber buttons and chips, with dark text on them, in both modes.
    static let amber = Color(light: 0xF5B544, dark: 0xF5B544)
    static let onAmber = Color(light: 0x1A1300, dark: 0x1A1300)
    /// Amber as text or an outline: deeper on light so it stays readable. Also the app's tint
    /// (AccentColor in Assets).
    static let amberText = Color(light: 0x9C5A00, dark: 0xF5B544)
    static let soldOut = Color(light: 0x8A867D, dark: 0x8A877F)

    static let boldFont = "SpaceGrotesk-Bold"
    static let semiboldFont = "SpaceGrotesk-SemiBold"

    private static func dayFormat(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_SG")
        f.timeZone = SGT.zone
        f.dateFormat = format
        return f
    }

    private static let weekday = dayFormat("EEE")
    private static let dayNumber = dayFormat("d")

    /// ("SAT", "19") for "2026-12-19", for the day blocks.
    static func dayParts(_ day: String) -> (weekday: String, number: String) {
        guard let date = SGT.date(fromDay: day) else { return ("", String(day.suffix(2))) }
        return (weekday.string(from: date).uppercased(), dayNumber.string(from: date))
    }
}

extension Font {
    /// Space Grotesk Bold, for titles; grows with the text size setting like `style`.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom(Theme.boldFont, size: size, relativeTo: style)
    }
}

extension View {
    /// Small capitals above a group: "NEXT UP", "TONIGHT · FILMHOUSE".
    func eyebrow(_ color: Color = Theme.secondary) -> some View {
        font(.caption.weight(.semibold)).tracking(1).foregroundStyle(color).textCase(.uppercase)
    }
}
