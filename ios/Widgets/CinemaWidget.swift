import SwiftUI
import WidgetKit

@main
struct CinemaWidgets: WidgetBundle {
    var body: some Widget {
        CinemaWidget()
    }
}

/// New films at the alert cinemas; the extra large size adds your next tickets and the Want to See
/// films showing now. Medium and extra large only (Max, 2026-12-18); it replaces the Claude-app widget.
struct CinemaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Cinema", provider: Provider()) { entry in
            CinemaWidgetView(entry: entry)
        }
        .configurationDisplayName("Cinema")
        .description("New films at Filmhouse, Shaw and AFA, your next tickets and the films you want to see.")
        .supportedFamilies(Self.families)
    }

    static var families: [WidgetFamily] {
        if #available(iOS 27.0, *) {
            return [.systemMedium, .systemExtraLargePortrait]
        }
        return [.systemMedium]
    }
}

/// A card's fill: the Marquee colour in full colour. On a tinted or clear Home Screen iOS draws the
/// whole widget in one colour by how opaque each part is, so a solid card hid the text on it
/// (seen on Max's clear Home Screen, 2026-12-20): there it's a faint fill.
private func cardFill(_ color: Color, _ mode: WidgetRenderingMode) -> Color {
    mode == .fullColor ? color : Color.white.opacity(0.14)
}

/// Titles in Space Grotesk SemiBold (the app's Marquee look), growing with the text size setting.
private func titleFont(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
    .custom(Theme.semiboldFont, size: size, relativeTo: style)
}

struct CinemaWidgetView: View {
    let entry: CinemaEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemMedium {
                MediumView(entry: entry)
            } else {
                ExtraLargeView(entry: entry)
            }
        }
        .foregroundStyle(Theme.ink)
        .containerBackground(for: .widget) { Theme.ground }
        .widgetURL(DeepLink.tab("new"))
    }
}

/// "2 today · 5 this week"
private func counts(_ entry: CinemaEntry) -> String {
    if entry.today > 0 { return "\(entry.today) today · \(entry.week) this week" }
    if entry.week > 0 { return "\(entry.week) this week" }
    return "Latest"
}

private func emptyText(_ entry: CinemaEntry) -> String {
    entry.loaded ? "Nothing new this week at Filmhouse, Shaw or AFA." : "Can't load the listings right now."
}

// MARK: Medium: four new films, two by two

private struct MediumView: View {
    let entry: CinemaEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("New").font(.display(18, relativeTo: .headline))
                Text(counts(entry)).font(.caption.weight(.medium)).foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Image(systemName: "popcorn.fill").font(.caption).foregroundStyle(Theme.amberText).widgetAccentable()
            }
            if entry.new.isEmpty {
                Spacer(minLength: 0)
                Text(emptyText(entry)).font(.subheadline).foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
            } else {
                let films = Array(entry.new.prefix(4))
                Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow { cell(films, 0); cell(films, 1) }
                    GridRow { cell(films, 2); cell(films, 3) }
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func cell(_ films: [WidgetFilm], _ index: Int) -> some View {
        if index < films.count {
            let film = films[index]
            Link(destination: film.link) {
                HStack(alignment: .top, spacing: 8) {
                    Poster(image: film.poster, width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(film.title).font(titleFont(13, relativeTo: .caption)).lineLimit(1)
                        CinemaName(key: film.cinema).font(.caption2.weight(.semibold))
                        Status(film: film).font(.caption2)
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
        }
    }
}

// MARK: Extra large: new films (as many as fit), next tickets, Want to See showing now

private struct ExtraLargeView: View {
    let entry: CinemaEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "popcorn.fill").font(.headline).foregroundStyle(Theme.amberText).widgetAccentable()
                Text("Cinema").font(.display(24, relativeTo: .title2))
                Spacer(minLength: 0)
                Text(counts(entry)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
            Text("New at Filmhouse, Shaw and AFA").eyebrow()
            Group {
                if entry.new.isEmpty {
                    Text(emptyText(entry)).font(.subheadline).foregroundStyle(Theme.secondary)
                } else {
                    WholeRows(spacing: 12) {
                        ForEach(entry.new) { NewRow(film: $0) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if let ticket = entry.ticket {
                Text("Next Up").eyebrow()
                TicketCard(ticket: ticket)
            }
            if !entry.wanted.isEmpty {
                Text("Want to See · Showing Now").eyebrow()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.wanted.prefix(3)) { WantRow(film: $0) }
                }
            }
        }
    }
}

private struct NewRow: View {
    let film: WidgetFilm

    var body: some View {
        Link(destination: film.link) {
            HStack(alignment: .top, spacing: 12) {
                Poster(image: film.poster, width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(film.title).font(titleFont(16, relativeTo: .subheadline)).lineLimit(2)
                    HStack(spacing: 4) {
                        CinemaName(key: film.cinema).fontWeight(.semibold)
                        Text("·").foregroundStyle(Theme.secondary)
                        Status(film: film)
                    }
                    .font(.caption)
                    if let line = film.line {
                        Text(line).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Your next ticket, as in the app's Tickets tab: the day as a block, the time in amber.
private struct TicketCard: View {
    let ticket: WidgetTicket
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let day = Theme.dayParts(ticket.dayKey)
        Link(destination: ticket.link) {
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Text(day.weekday).font(.caption2.weight(.semibold)).foregroundStyle(Theme.amberText)
                    Text(day.number).font(.display(18, relativeTo: .headline))
                }
                .frame(width: 46, height: 46)
                .background(cardFill(Theme.ground, mode), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ticket.title).font(titleFont(15, relativeTo: .subheadline)).lineLimit(1)
                    Text([ticket.day, ticket.time, ticket.cinema].compactMap { $0 }.filter { !$0.isEmpty }
                            .joined(separator: " · "))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.amberText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if ticket.eticket {
                    Image(systemName: "qrcode").font(.title3).foregroundStyle(Theme.amberText)
                        .accessibilityLabel("E-ticket saved")
                }
            }
            .padding(10)
            .background(cardFill(Theme.surface, mode), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

private struct WantRow: View {
    let film: WidgetFilm

    var body: some View {
        Link(destination: film.link) {
            HStack(spacing: 10) {
                Poster(image: film.poster, width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(film.title).font(titleFont(13, relativeTo: .caption)).lineLimit(1)
                    Text([film.cinemas, film.next].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: Pieces

/// "Showing now" / "Coming soon", or "Tickets on sale" in amber, as everything you can book is in the app.
private struct Status: View {
    let film: WidgetFilm

    var body: some View {
        Text(film.status)
            .fontWeight(film.onSale ? .semibold : .regular)
            .foregroundStyle(film.onSale ? Theme.amberText : Theme.secondary)
            .lineLimit(1)
    }
}

private struct CinemaName: View {
    let key: String

    var body: some View {
        Text(Cinemas.shortNames[key] ?? key).foregroundStyle(Cinemas.color(key)).lineLimit(1)
    }
}

private struct Poster: View {
    let image: UIImage?
    let width: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
            } else {
                Rectangle().fill(cardFill(Theme.surface, mode))
                    .overlay { Image(systemName: "film").font(.caption2).foregroundStyle(Theme.secondary) }
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

/// A column that shows as many whole rows as fit and leaves out the rest, since widget sizes
/// differ between iPhones (and the iPhone Duo's are unknown).
private struct WholeRows: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let limit = proposal.height ?? .infinity
        var used: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let next = used + (index > 0 ? spacing : 0) + subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            if next > limit { break }
            used = next
        }
        return CGSize(width: width, height: used)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        var full = false
        for subview in subviews {
            let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            full = full || y + height > bounds.maxY + 0.5
            // Rows that don't fit go far outside the widget, which clips them.
            let origin = full ? CGPoint(x: bounds.minX, y: bounds.maxY + 10_000) : CGPoint(x: bounds.minX, y: y)
            subview.place(at: origin, proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }
}
