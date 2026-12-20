import SwiftUI

/// An exhibition's page (the art beta, 2.0): its picture, dates, opening night, hours, where it
/// is (tap for Maps), sagg.info's description and the sites that list it.
struct ExhibitionView: View {
    let id: String
    @Environment(ArtCatalog.self) private var art
    @Environment(Personal.self) private var personal

    var body: some View {
        if let show = art.show(id, personal.artWant[id]) {
            ExhibitionDetail(show: show, listed: true)
        } else if let saved = personal.artWant[id] {
            ExhibitionDetail(show: saved.show(id: id), listed: false)
        } else {
            ContentUnavailableView("No Longer Listed", systemImage: "photo.artframe",
                                   description: Text("Neither sagg.info nor ArtRabbit lists this exhibition any more."))
        }
    }
}

private struct ExhibitionDetail: View {
    let show: Show
    /// A site still lists it (else it's a show on Want to See that has gone).
    let listed: Bool
    @Environment(ArtCatalog.self) private var art
    @Environment(Personal.self) private var personal
    @Environment(Notifications.self) private var notifications
    @Environment(\.openURL) private var openURL

    var body: some View {
        let today = SGT.day()
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !show.images.isEmpty {
                    ArtPicture(urls: show.images)
                }
                VStack(alignment: .leading, spacing: 0) {
                    heading(today)
                    wantButton(today).padding(.top, 18)
                    if let opening = show.openingNight, opening >= SGT.stamp() {
                        openingNight(opening).padding(.top, 18)
                    }
                    visit.padding(.top, 28)
                    if let summary = show.summary, !summary.isEmpty {
                        about(summary, from: show.summaryFrom ?? "sagg.info").padding(.top, 28)
                    }
                    if let links = show.links, !links.isEmpty {
                        sites(links).padding(.top, 28)
                    }
                }
                .padding(.horizontal)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .groundBackground()
        .navigationTitle(show.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The title is on the page; the bar keeps only the buttons.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            ToolbarItem(placement: .topBarTrailing) {
                if let link = show.links?.first, let url = URL(string: link.url) {
                    ShareLink(item: url)
                }
            }
        }
    }

    private func heading(_ today: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(show.isMuseum ? "Museum" : "Gallery").eyebrow(Theme.amberText)
            Text(show.title)
                .font(.display(30, relativeTo: .largeTitle))
                .foregroundStyle(Theme.ink)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            if !show.place.isEmpty {
                Text(show.place).font(.headline).foregroundStyle(Theme.ink).padding(.top, 8)
            }
            if let organiser = show.organiser, !organiser.isEmpty, organiser != show.place {
                Text("By \(organiser)").font(.subheadline).foregroundStyle(Theme.secondary).padding(.top, 2)
            }
            Text(status(today))
                .font(.title3.weight(.semibold))
                .foregroundStyle(show.closingSoon(today) ? Theme.amberText : Theme.ink)
                .padding(.top, 14)
            Text(dates(today))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .padding(.top, 2)
            if !listed {
                Text("No longer listed on sagg.info or ArtRabbit.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .padding(.top, 8)
            }
        }
    }

    /// "Closing soon · until Sat 3 Jan", else the card's status.
    private func status(_ today: String) -> String {
        let line = show.status(today)
        guard show.closingSoon(today), line.hasPrefix("Until ") else { return line }
        return "Closing soon · until " + String(line.dropFirst("Until ".count))
    }

    /// "21 Nov 2026 – 23 Dec 2026", and how long a long-running show has been on.
    private func dates(_ today: String) -> String {
        let range = ArtDay.range(show.opens, show.closes)
        return show.longRunning(today) ? "\(range) · long-running" : range
    }

    private func wantButton(_ today: String) -> some View {
        let wanted = personal.wants(show)
        let reminder = wanted && notifications.want ? ArtReminders.date(closes: show.closes) : nil
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                personal.toggleWant(show)
            } label: {
                Label(wanted ? "On Your List" : "Want to See", systemImage: wanted ? "star.fill" : "star")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(MarqueeButtonStyle(prominent: !wanted))
            .sensoryFeedback(.selection, trigger: wanted)
            if let reminder {
                Text("A reminder comes on \(ArtDay.short(SGT.day(reminder))), a week before it closes.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    private func openingNight(_ opening: String) -> some View {
        let parts = Theme.dayParts(String(opening.prefix(10)))
        return HStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(parts.weekday).font(.caption2.weight(.semibold)).tracking(0.5)
                Text(parts.number).font(.display(19, relativeTo: .title3)).monospacedDigit()
            }
            .frame(width: 58, height: 58)
            .foregroundStyle(Theme.onAmber)
            .background(Theme.amber, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Opening Night").eyebrow(Theme.amberText)
                Text("\(SGT.shortDay(String(opening.prefix(10)))), \(SGT.time(opening))")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Opening hours and the address (tap for Maps).
    @ViewBuilder
    private var visit: some View {
        let place = show.address ?? (show.place.isEmpty ? nil : show.place)
        if show.hours != nil || place != nil {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("Visit")
                if let hours = show.hours, !hours.isEmpty {
                    infoRow("clock", hours, action: nil)
                }
                if let place {
                    infoRow("mappin.and.ellipse", place) { openMaps(place) }
                }
            }
        }
    }

    private func infoRow(_ icon: String, _ text: String, action: (() -> Void)?) -> some View {
        let row = HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.amberText)
                .frame(width: 24)
            Text(text)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if action != nil {
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.amberText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        return Group {
            if let action {
                Button(action: action) { row }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens it in Maps")
            } else {
                row
            }
        }
    }

    private func openMaps(_ place: String) {
        let query = place.localizedCaseInsensitiveContains("singapore") ? place : "\(place), Singapore"
        var parts = URLComponents(string: "https://maps.apple.com/")
        parts?.queryItems = [URLQueryItem(name: "q", value: query)]
        if let url = parts?.url { openURL(url) }
    }

    private func about(_ summary: String, from: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("About")
            Text(summary)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("From \(from)")
                .font(.caption)
                .foregroundStyle(Theme.secondary)
        }
    }

    /// The sites that list it: more pictures, the artists, the gallery's own page.
    private func sites(_ links: [ShowLink]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("More on the Web")
            ForEach(links, id: \.self) { link in
                Button {
                    Browser.open(link.url)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "safari").foregroundStyle(Theme.amberText).frame(width: 24)
                        Text(link.source.isEmpty ? "The Last Page It Was On" : art.linkName(link))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.amberText)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 52)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The exhibition's picture, whole (artworks aren't cropped), on the page's ground.
/// If none loads, the page goes without (no empty box at the top).
struct ArtPicture: View {
    let urls: [URL]
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {  // a stack, not a Group: the task below must outlive a failed load
            if let shown = image ?? urls.lazy.compactMap({ ImageCache.shared.cached($0) }).first {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: 420)
                    .padding(.horizontal)
                    .padding(.top, 8)
            } else if !failed {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.surface)
                    .aspectRatio(3 / 2, contentMode: .fit)
                    .padding(.horizontal)
                    .padding(.top, 8)
            }
        }
        .accessibilityHidden(true)
        .task(id: urls) {
            image = nil
            failed = false
            for url in urls {
                if let loaded = await ImageCache.shared.load(url) {
                    image = loaded
                    return
                }
            }
            failed = true
        }
    }
}
