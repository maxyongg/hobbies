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

private let accent = Color(light: 0xB4441F, dark: 0xF08A5D)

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
        .containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("New").font(.caption.weight(.bold)).foregroundStyle(accent)
                Text(counts(entry)).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Image(systemName: "popcorn.fill").font(.caption).foregroundStyle(accent)
            }
            if entry.new.isEmpty {
                Spacer(minLength: 0)
                Text(emptyText(entry)).font(.subheadline).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                let films = Array(entry.new.prefix(4))
                Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 8) {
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
            Link(destination: films[index].link) {
                HStack(alignment: .top, spacing: 8) {
                    Poster(image: films[index].poster, width: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(films[index].title).font(.caption.weight(.semibold)).lineLimit(1)
                        CinemaName(key: films[index].cinema).font(.caption2.weight(.semibold))
                        Text(films[index].status).font(.caption2)
                            .foregroundStyle(films[index].onSale ? accent : .secondary).lineLimit(1)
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("Cinema", systemImage: "popcorn.fill").font(.headline).foregroundStyle(accent)
                Spacer(minLength: 0)
                Text(counts(entry)).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            SectionTitle(text: "New at Filmhouse, Shaw and AFA")
            Group {
                if entry.new.isEmpty {
                    Text(emptyText(entry)).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    WholeRows(spacing: 10) {
                        ForEach(entry.new) { NewRow(film: $0) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if let ticket = entry.ticket {
                SectionTitle(text: "Your Next Tickets")
                TicketRow(ticket: ticket)
            }
            if !entry.wanted.isEmpty {
                SectionTitle(text: "Want to See · Showing Now")
                VStack(alignment: .leading, spacing: 6) {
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
            HStack(alignment: .top, spacing: 10) {
                Poster(image: film.poster, width: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(film.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    HStack(spacing: 4) {
                        CinemaName(key: film.cinema).fontWeight(.semibold)
                        Text("·").foregroundStyle(.secondary)
                        Text(film.status).foregroundStyle(film.onSale ? accent : .secondary)
                    }
                    .font(.caption)
                    .lineLimit(1)
                    if let line = film.line {
                        Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct TicketRow: View {
    let ticket: WidgetTicket

    var body: some View {
        Link(destination: ticket.link) {
            HStack(spacing: 10) {
                Poster(image: ticket.poster, width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ticket.day) · \(ticket.time)").font(.subheadline.weight(.bold)).foregroundStyle(accent)
                    Text(ticket.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let cinema = ticket.cinema, !cinema.isEmpty {
                        Text(cinema).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if ticket.eticket {
                    Image(systemName: "qrcode").font(.title3).foregroundStyle(.secondary)
                        .accessibilityLabel("E-ticket saved")
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct WantRow: View {
    let film: WidgetFilm

    var body: some View {
        Link(destination: film.link) {
            HStack(spacing: 8) {
                Poster(image: film.poster, width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(film.title).font(.caption.weight(.semibold)).lineLimit(1)
                    Text([film.cinemas, film.next].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: Pieces

private struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
    }
}

private struct CinemaName: View {
    let key: String

    var body: some View {
        Text(Cinemas.shortNames[key] ?? key).foregroundStyle(Cinemas.color(key))
    }
}

private struct Poster: View {
    let image: UIImage?
    let width: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                    .overlay { Image(systemName: "film").font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: 4))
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
