import Foundation

/// Singapore time: screening times, tickets and the scraper's timestamps all use it.
enum SGT {
    static let zone = TimeZone(identifier: "Asia/Singapore")!

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }()

    private static func fixed(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = format
        return f
    }

    private static func display(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.timeZone = zone
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    private static let minuteFormat = fixed("yyyy-MM-dd'T'HH:mm")
    private static let dayFormat = fixed("yyyy-MM-dd")
    private static let iso = ISO8601DateFormatter()
    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = zone
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()
    private static let shortDayFormat = display("EEEdMMM")
    private static let longDayFormat = display("EEEdMMMy")

    /// "2026-10-30T16:10" for `date`, the format of showtimes.json and tickets.
    static func stamp(_ date: Date = Date()) -> String { minuteFormat.string(from: date) }
    /// "2026-10-30"
    static func day(_ date: Date = Date()) -> String { dayFormat.string(from: date) }

    static func date(fromStamp s: String) -> Date? { minuteFormat.date(from: String(s.prefix(16))) }
    static func date(fromDay s: String) -> Date? { dayFormat.date(from: String(s.prefix(10))) }
    /// "2026-10-29T21:51:51+08:00"
    static func date(fromISO s: String) -> Date? { iso.date(from: s) }

    /// "4:10 PM" (the phone's 12/24-hour setting) for "2026-10-30T16:10".
    static func time(_ stamp: String) -> String {
        date(fromStamp: stamp).map(timeFormat.string(from:)) ?? String(stamp.suffix(5))
    }

    /// "Today", "Tomorrow", else "Sat 22 Nov": for screenings and tickets to come.
    static func shortDay(_ day: String, now: Date = Date()) -> String {
        if day == Self.day(now) { return "Today" }
        if day == Self.day(now.addingTimeInterval(86_400)) { return "Tomorrow" }
        return date(fromDay: day).map(shortDayFormat.string(from:)) ?? day
    }

    /// "Today", "Yesterday", else "Sat 22 Nov 2026": for days gone by.
    static func pastDay(_ day: String, now: Date = Date()) -> String {
        if day == Self.day(now) { return "Today" }
        if day == Self.day(now.addingTimeInterval(-86_400)) { return "Yesterday" }
        return date(fromDay: day).map(longDayFormat.string(from:)) ?? day
    }

    /// The next whole hour, a default for a new ticket.
    static func nextHour(after now: Date = Date()) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: now.addingTimeInterval(3600))
        return calendar.date(from: parts) ?? now
    }
}

enum ISO {
    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// "2026-12-18T03:04:05.678Z", like JavaScript's toISOString().
    static func now() -> String { formatter.string(from: Date()) }
}
