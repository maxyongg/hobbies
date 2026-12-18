import Foundation

/// Merging the same film across cinemas: a port of `cleanTitle`, `filmKey` and `variants`
/// in site/app.js. CinemaTests checks both give the same answers for real titles.
enum FilmKey {
    // [M], (4K Restoration), (ENGLISH), [CANTO]
    private static let brackets = regex(#"\s*[\[(][^\])]*[\])]"#)
    private static let spaces = regex(#"\s+"#)
    private static let trailing = regex(#"[\s:–-]+$"#)
    private static let studio = regex(#"^(marvel studios|disney and pixars|disney pixars|disneys|dc studios|dreamworks)\s+"#)
    // GV appends the Chinese title ("The Violinist 沧海琴声"); ignore a CJK tail after a Latin title.
    private static let cjkTail = regex(#"([a-z0-9!?.)])\s+[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}][^a-z]*$"#)
    private static let marks = regex(#"[\u0300-\u036f]"#)
    private static let apostrophes = regex(#"[’']"#)
    private static let nonWord = regex(#"[^\p{L}\p{N}]+"#)
    private static let bracketed = regex(#"[\[(]([^\])]*)[\])]"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are constants; a typo fails every test, so this can't ship broken.
        try! NSRegularExpression(pattern: pattern)
    }

    private static func replace(_ re: NSRegularExpression, _ s: String, _ template: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    /// "Spirited Away (Japanese) [PG]" -> "Spirited Away"
    static func clean(_ title: String) -> String {
        var s = replace(brackets, title, "")
        s = replace(spaces, s, " ")
        s = replace(trailing, s, "")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? title : s
    }

    /// "Marvel Studios’ Avengers: Doomsday (Atmos)" -> "avengers doomsday"
    static func key(_ title: String) -> String {
        var s = clean(title).lowercased()
        s = replace(cjkTail, s, "$1")
        s = s.decomposedStringWithCompatibilityMapping // Amélie -> amelie
        s = replace(marks, s, "")
        s = replace(apostrophes, s, "")
        s = s.replacingOccurrences(of: "&", with: " and ")
        s = replace(nonWord, s, " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return replace(studio, s, "")
    }

    /// "Flashdance (1983) (4K)" -> ["1983", "4K"]
    static func variants(_ title: String) -> [String] {
        let ns = title as NSString
        return bracketed.matches(in: title, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
