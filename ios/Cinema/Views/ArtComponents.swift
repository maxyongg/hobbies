import SwiftUI

// The art beta (2.0): pieces shared by its lists and Want to See, in the Marquee look.

/// Films or art on Now, Soon and New (Max: a Films | Art switch). Remembered, and the same on all three.
enum BrowseMode: String, CaseIterable, Identifiable {
    case films, art

    var id: String { rawValue }
    var label: String { self == .films ? "Films" : "Art" }
    var icon: String { self == .films ? "film" : "photo.artframe" }
}

/// Now, Soon or New: the film list or the art one, as the switch says.
struct ModeTab<Films: View, Art: View>: View {
    @AppStorage("mode") private var mode: BrowseMode = .films
    @ViewBuilder var films: Films
    @ViewBuilder var art: Art

    var body: some View {
        switch mode {
        case .films: films
        case .art: art
        }
    }
}

/// The Films | Art switch at the top of Now, Soon and New: two halves of a capsule, amber when picked.
struct ModeSwitch: View {
    @AppStorage("mode") private var mode: BrowseMode = .films

    var body: some View {
        HStack(spacing: 4) {
            ForEach(BrowseMode.allCases) { option in
                let on = mode == option
                Button {
                    mode = option
                } label: {
                    Label(option.label, systemImage: option.icon)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(on ? Theme.onAmber : Theme.ink)
                        .background { if on { Capsule().fill(Theme.amber) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.surface, in: Capsule())
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: mode)
    }
}

/// All, museums or galleries: the chips along the top of the art lists.
enum ArtKind: String, CaseIterable, Identifiable {
    case all, museum, gallery

    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "All"
        case .museum: "Museums"
        case .gallery: "Galleries"
        }
    }

    func includes(_ show: Show) -> Bool {
        switch self {
        case .all: true
        case .museum: show.isMuseum
        case .gallery: !show.isMuseum
        }
    }
}

struct KindChips: View {
    @Binding var kind: ArtKind

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ArtKind.allCases) { option in
                    let on = kind == option
                    Button {
                        kind = on ? .all : option
                    } label: {
                        Text(option.label)
                            .font(.subheadline.weight(on ? .semibold : .medium))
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
            .padding(.horizontal)
            .padding(.vertical, 2)
        }
        .sensoryFeedback(.selection, trigger: kind)
    }
}

/// An exhibition as a landscape card: its picture, where, what, until when.
struct ShowCard: View {
    let show: Show
    let today: String
    /// Fixed width in a shelf; nil fills its grid column.
    var width: CGFloat?
    @Environment(Personal.self) private var personal
    @Environment(\.shownPick) private var shown

    var body: some View {
        PickLink(pick: .show(show.id), row: false) {
            VStack(alignment: .leading, spacing: 4) {
                ArtImage(show: show, urls: show.images, cornerRadius: 12, aspect: 3 / 2)
                    .overlay {
                        // The show open beside the list (wide screens).
                        if shown == .show(show.id) {
                            RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.amber, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if personal.wants(show) {
                            Image(systemName: "star.fill")
                                .font(.caption.bold())
                                .foregroundStyle(Theme.amber)
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(8)
                        }
                    }
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                    .padding(.bottom, 6)
                if !show.place.isEmpty {
                    Text(show.place).eyebrow().lineLimit(1)
                }
                Text(show.title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                ShowWhen(show: show, today: today)
            }
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? CGFloat.infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { ShowActions(show: show) }
    }
}

/// "Until Sat 31 Jan" (amber when it closes within two weeks), "Opens Fri 16 Jan" and its opening night.
struct ShowWhen: View {
    let show: Show
    let today: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(show.status(today))
                .font(.caption.weight(show.closingSoon(today) ? .semibold : .regular))
                .foregroundStyle(show.closingSoon(today) ? Theme.amberText : Theme.secondary)
            if show.isSoon(today), let line = show.openingLine {
                Text(line).font(.caption).foregroundStyle(Theme.secondary)
            }
        }
    }
}

/// An exhibition as a list row (New, Want to See).
struct ShowRow: View {
    let show: Show
    let today: String

    var body: some View {
        HStack(spacing: 12) {
            ArtImage(show: show, urls: show.smallImages, cornerRadius: 8, aspect: 1, compact: true)
                .frame(width: 64)
            VStack(alignment: .leading, spacing: 3) {
                if !show.place.isEmpty {
                    Text(show.place)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(show.title).font(.headline).lineLimit(2)
                ShowWhen(show: show, today: today)
            }
        }
        .opacity(show.isClosed(today) ? 0.55 : 1)
    }
}

/// An exhibition's picture, cropped to fill, or a placeholder when it has none or none loads.
/// Many shows have none: ArtRabbit's pictures refuse to load outside its site (2.0.1).
struct ArtImage: View {
    let show: Show
    let urls: [URL]
    var cornerRadius: CGFloat = 12
    var aspect: CGFloat = 3 / 2
    var compact = false
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                if let shown = image ?? urls.lazy.compactMap({ ImageCache.shared.cached($0) }).first {
                    Image(uiImage: shown).resizable().scaledToFill()
                } else if failed || urls.isEmpty {
                    ArtPlaceholder(museum: show.isMuseum, compact: compact)
                } else {
                    Rectangle().fill(Theme.surface)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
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
                image = nil
                failed = true
            }
    }
}

/// Stands in for a missing picture: a warm panel with a museum's columns or a gallery's frame.
struct ArtPlaceholder: View {
    let museum: Bool
    var compact = false

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.surface)
            LinearGradient(colors: [Theme.amber.opacity(0.28), Theme.amber.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: museum ? "building.columns" : "photo.artframe")
                .font(compact ? .title3 : .system(size: 34, weight: .light))
                .foregroundStyle(Theme.amberText.opacity(0.75))
        }
    }
}

extension Show {
    /// Row thumbnails: the small image first.
    var smallImages: [URL] { unique([thumb, image].compactMap { $0 }).compactMap(URL.init(string:)) }
}

/// Long-press on an exhibition.
struct ShowActions: View {
    let show: Show
    @Environment(ArtCatalog.self) private var art
    @Environment(Personal.self) private var personal

    var body: some View {
        let wanted = personal.wants(show)
        Button {
            personal.toggleWant(show)
        } label: {
            Label(wanted ? "Remove from Want to See" : "Want to See", systemImage: wanted ? "star.slash" : "star")
        }
        Section {
            ForEach(show.links ?? [], id: \.self) { link in
                Button {
                    Browser.open(link.url)
                } label: {
                    Label("Open on \(art.sourceName(link.source))", systemImage: "safari")
                }
            }
        }
    }
}

/// When the art listings were last checked, and any site that couldn't be read or has gone quiet.
struct ArtStatusFooter: View {
    @Environment(ArtCatalog.self) private var art

    var body: some View {
        VStack(spacing: 4) {
            if let error = art.error { Text(error) }
            if let checked = art.checked {
                Text("Checked \(checked, format: .relative(presentation: .named)). From sagg.info and ArtRabbit, about twice a day.")
            }
            ForEach(art.problems, id: \.self) { Text($0) }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding()
    }
}

/// Loading, a failed load, no search results, or nothing for the chips picked.
struct ArtEmptyState: View {
    let query: String
    /// What to say when there's nothing to show.
    let title: String
    let text: String
    @Environment(ArtCatalog.self) private var art

    var body: some View {
        if !art.loaded {
            if art.error == nil {
                ProgressView("Loading exhibitions…")
            } else {
                ContentUnavailableView {
                    Label("Can't Load Exhibitions", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(art.error ?? "")
                } actions: {
                    Button("Try Again") { Task { await art.refresh() } }
                }
            }
        } else if !query.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ContentUnavailableView(title, systemImage: "photo.artframe", description: Text(text))
        }
    }
}
