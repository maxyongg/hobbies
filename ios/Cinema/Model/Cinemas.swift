import SwiftUI

enum Cinemas {
    /// The order cinemas are listed in (the scraper's registry), unknown ones after.
    static let order = ["filmhouse", "shaw", "afa", "gv", "sfs", "objectifs"]

    static let names = [
        "filmhouse": "Filmhouse", "shaw": "Shaw Theatres", "afa": "Asian Film Archive",
        "gv": "Golden Village", "sfs": "Singapore Film Society", "objectifs": "Objectifs",
    ]

    static let shortNames = ["filmhouse": "Filmhouse", "shaw": "Shaw", "afa": "AFA", "gv": "GV", "sfs": "SFS",
                             "objectifs": "Objectifs"]

    /// Poster hosts that load reliably come first; Shaw's image proxy refuses some.
    static let posterOrder = ["filmhouse", "gv", "sfs", "afa", "shaw", "objectifs"]  // Objectifs: wide banners

    /// One colour per cinema, as on the web app.
    static func color(_ key: String) -> Color {
        switch key {
        case "filmhouse": Color(light: 0xB4441F, dark: 0xF08A5D)
        case "shaw": Color(light: 0x2160A8, dark: 0x6AA5EC)
        case "afa": Color(light: 0x7A4BB0, dark: 0xB48AE8)
        case "gv": Color(light: 0xB8860B, dark: 0xE5B84B)
        case "sfs": Color(light: 0x2E7D32, dark: 0x74C77A)
        case "objectifs": Color(light: 0x00838F, dark: 0x4DD0E1)
        default: Color(light: 0x6D6A63, dark: 0x9B998F)
        }
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Runtime and ratings as text.
enum Fmt {
    /// "1h 52m", "2h", "45m"
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return [h > 0 ? "\(h)h" : nil, m > 0 ? "\(m)m" : nil].compactMap { $0 }.joined(separator: " ")
    }

    static func one(_ value: Double) -> String { String(format: "%.1f", value) }

    /// "1h 52m · IMDb 7.8 · LB 3.9"
    static func line(_ rating: Rating?) -> String? {
        guard let rating else { return nil }
        let parts = [
            rating.runtime.map(duration),
            rating.film.imdb.map { "IMDb \(one($0))" },
            rating.film.letterboxd.map { "LB \(one($0))" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
