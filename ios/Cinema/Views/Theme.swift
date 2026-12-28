import SwiftUI
import UIKit

extension Theme {
    /// Navigation titles in Space Grotesk, growing with the text size setting.
    @MainActor static func styleBars() {
        guard let large = UIFont(name: boldFont, size: 34), let inline = UIFont(name: boldFont, size: 18) else { return }
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline)]
    }
}

extension View {
    /// The Marquee ground behind a list or scroll view.
    func groundBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.ground)
    }
}

/// A section title in Space Grotesk.
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.display(20, relativeTo: .title3))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The big buttons: amber with dark text (Add Tickets, Show E-ticket), or a plain card.
struct MarqueeButtonStyle: ButtonStyle {
    var prominent = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(prominent ? Theme.onAmber : Theme.ink)
            .background(prominent ? Theme.amber : Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A screening time: amber outline, tap to book; sold out struck through and dimmed.
struct TimeChip: View {
    let session: Session
    /// The cinema or hall, when a film's times are at several.
    var caption: String?
    /// Fills its column, in a grid of times.
    var fills = false

    var body: some View {
        let time = SGT.time(session.start)
        Button {
            Browser.open(session.url)
        } label: {
            VStack(spacing: 1) {
                Text(time)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .strikethrough(session.soldOut)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let caption, !caption.isEmpty {
                    Text(caption).font(.caption2).lineLimit(1)
                }
            }
            .padding(.horizontal, fills ? 6 : 14)
            .padding(.vertical, 4)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 44)
            .foregroundStyle(session.soldOut ? Theme.soldOut : Theme.amberText)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(session.soldOut ? Theme.rule : Theme.amberText, lineWidth: 1.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((session.soldOut ? "\(time), sold out" : "Book \(time)")
                            + (session.night == nil ? "" : ", after midnight"))
    }
}

/// A day to pick on the film page: weekday over the date, amber when picked.
struct DayChip: View {
    let day: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let parts = Theme.dayParts(day)
        Button(action: action) {
            VStack(spacing: 2) {
                Text(parts.weekday).font(.caption2.weight(.semibold)).tracking(0.5)
                Text(parts.number).font(.display(19, relativeTo: .title3)).monospacedDigit()
            }
            .frame(minWidth: 58, minHeight: 58)
            .foregroundStyle(selected ? Theme.onAmber : Theme.ink)
            .background(selected ? Theme.amber : Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SGT.shortDay(day))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// All cinemas, or just one: the chips along the top of Now Showing and Coming Soon.
struct CinemaChips: View {
    @Binding var only: String
    let sources: [String]
    @Environment(Catalog.self) private var catalog

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", dot: nil, on: only.isEmpty) { only = "" }
                ForEach(sources, id: \.self) { source in
                    chip(catalog.shortName(source), dot: Cinemas.color(source), on: only == source) {
                        only = only == source ? "" : source
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 2)
        }
        .sensoryFeedback(.selection, trigger: only)
    }

    private func chip(_ title: String, dot: Color?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(title).font(.subheadline.weight(on ? .semibold : .medium))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .foregroundStyle(on ? Theme.onAmber : Theme.ink)
            .background(on ? Theme.amber : Theme.surface, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
