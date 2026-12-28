import SwiftUI
import UniformTypeIdentifiers

// MARK: Posters

/// Posters, downscaled once and kept in memory, so scrolling back shows them at once.
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, UIImage>()

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> UIImage? {
        if let image = cached(url) { return image }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 { return nil }
            guard let image = UIImage(data: data), image.size.width > 2 else { return nil } // Shaw's 1x1 stand-in
            let scale = min(1, 900 / max(image.size.height, 1))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let small = await image.byPreparingThumbnail(ofSize: size) ?? image
            cache.setObject(small, forKey: url as NSURL)
            return small
        } catch {
            return nil
        }
    }
}

/// A 2:3 poster: each cinema's in turn until one loads, else a film symbol.
struct PosterImage: View {
    let urls: [URL]
    var cornerRadius: CGFloat = 10
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                if let shown = image ?? urls.lazy.compactMap({ ImageCache.shared.cached($0) }).first {
                    Image(uiImage: shown).resizable().scaledToFill()
                } else if failed || urls.isEmpty {
                    ZStack {
                        Rectangle().fill(.fill.secondary)
                        Image(systemName: "film").font(.title2).foregroundStyle(.secondary)
                    }
                } else {
                    Rectangle().fill(.fill.tertiary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
            .task(id: urls) {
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

// MARK: Small pieces

/// Wraps its children onto new lines (cinema tags, screening times).
///
/// Measuring and placing break lines in the same place: both use the width the parent proposed
/// (with half a point to spare), never the bounds. The bounds are the measured size rounded to
/// pixels, so wrapping at their edge could send the last tag to a line that measuring never
/// counted, and it overlapped the text below ("Filmhouse Shaw" on a card, 1.2).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arranged = arrange(subviews, width: proposal.width ?? .infinity)
        for (view, frame) in zip(subviews, arranged.frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    /// Each child's frame, and the size of the whole, with lines at most `width` wide.
    func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        arrange(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, width: width)
    }

    func arrange(sizes: [CGSize], width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > width + 0.5 {
                y += line + lineSpacing
                x = 0
                line = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            line = max(line, size.height)
        }
        return (frames, CGSize(width: widest, height: y + line))
    }
}

struct CinemaTags: View {
    let sources: [String]
    @Environment(Catalog.self) private var catalog

    var body: some View {
        FlowLayout(spacing: 4, lineSpacing: 4) {
            ForEach(sources, id: \.self) { source in
                Text(catalog.shortName(source))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Cinemas.color(source))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Cinemas.color(source).opacity(0.14), in: Capsule())
            }
        }
    }
}

/// "Tickets on sale" (· which cinemas, when the film is at several).
struct OnSaleLabel: View {
    var cinemas: [String] = []

    var body: some View {
        Label(cinemas.isEmpty ? "Tickets on sale" : "Tickets on sale · \(cinemas.joined(separator: ", "))",
              systemImage: "ticket.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tint)
    }
}

/// Your tickets for the film, else its next screening.
struct NextUp: View {
    let film: Film
    @Environment(Personal.self) private var personal

    var body: some View {
        if let ticket = personal.upcoming(for: film.key).first {
            Label("\(SGT.shortDay(ticket.day)) · \(SGT.time(ticket.start))", systemImage: "ticket.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tint)
        } else if let next = film.nextSession() {
            Text("Next: \(SGT.shortDay(next.day)) \(SGT.time(next.start))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct RatingButtons: View {
    let rating: Rating?
    /// Off when Letterboxd's own box is under the buttons: its rating is live, ours may be old.
    var showsLetterboxd = true

    var body: some View {
        if let rating {
            HStack(spacing: 8) {
                if let value = rating.film.imdb, let url = rating.imdbURL { pill("IMDb", value, url) }
                // Letterboxd's rating, or (since it blocked the scheduled run on 15 Dec 2026) a link
                // to the film there: opens the Letterboxd app if it's installed, else Safari.
                if let url = rating.letterboxdURL { pill("Letterboxd", showsLetterboxd ? rating.film.letterboxd : nil, url) }
            }
        }
    }

    private func pill(_ name: String, _ value: Double?, _ url: URL) -> some View {
        Button {
            Browser.open(url)
        } label: {
            HStack(spacing: 5) {
                Text(name).fontWeight(.semibold).foregroundStyle(Theme.amberText)
                if let value {
                    Text(Fmt.one(value)).monospacedDigit().foregroundStyle(Theme.ink)
                }
                if value == nil || name == "Letterboxd" {
                    Image(systemName: "arrow.up.right").imageScale(.small).foregroundStyle(Theme.secondary)
                }
            }
            .font(.footnote)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.map { "\(name) rating \(Fmt.one($0))" } ?? "Open in \(name)")
    }
}

/// When the listings were last checked, and any cinema whose check failed.
struct StatusFooter: View {
    @Environment(Catalog.self) private var catalog

    var body: some View {
        VStack(spacing: 4) {
            if let error = catalog.error { Text(error) }
            if let checked = catalog.checked {
                Text("Checked \(checked, format: .relative(presentation: .named)). Listings update about twice a day.")
            }
            ForEach(catalog.sourceKeys.filter { catalog.problem($0) != nil }, id: \.self) { source in
                Text("\(catalog.name(source)) couldn't be checked: \(catalog.problem(source) ?? "")")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding()
    }
}

// MARK: Sort and filter

/// Hidden cinemas, kept as "gv,sfs" in the app's settings.
enum Hidden {
    static func decode(_ raw: String) -> Set<String> { Set(raw.split(separator: ",").map(String.init)) }
    static func encode(_ set: Set<String>) -> String { set.sorted().joined(separator: ",") }
}

struct FilterMenu: View {
    @Binding var sort: FilmSort
    @Binding var hiddenRaw: String
    var showSort = true
    @Environment(Catalog.self) private var catalog

    var body: some View {
        let hidden = Hidden.decode(hiddenRaw)
        Menu {
            if showSort {
                Picker("Sort By", selection: $sort) {
                    ForEach(FilmSort.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Section("Cinemas") {
                ForEach(catalog.sourceKeys, id: \.self) { source in
                    Toggle(isOn: Binding(
                        get: { !hidden.contains(source) },
                        set: { on in
                            var h = hidden
                            if on { h.remove(source) } else { h.insert(source) }
                            hiddenRaw = Hidden.encode(h)
                        }
                    )) {
                        Text(catalog.name(source))
                        if let problem = catalog.problem(source) { Text("Last check failed: \(problem)") }
                    }
                }
                if !hidden.isEmpty {
                    Button("Show All Cinemas") { hiddenRaw = "" }
                }
            }
            .menuActionDismissBehavior(.disabled)
        } label: {
            Label("Sort and Filter", systemImage: hidden.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
    }
}

// MARK: Back up and restore

/// The Want to See and Tickets lists live on this iPhone; this moves them to and from a file
/// (the web app's backup format, so a backup from Safari restores here too).
struct BackupToolbar: ViewModifier {
    @Environment(Personal.self) private var personal
    @State private var importing = false
    @State private var message: String?
    @State private var notifications = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            backUp()
                        } label: {
                            Label("Back Up Lists…", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            importing = true
                        } label: {
                            Label("Restore from a Backup…", systemImage: "square.and.arrow.down")
                        }
                        Divider()
                        Button {
                            notifications = true
                        } label: {
                            Label("Notifications…", systemImage: "bell")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $notifications) { NotificationsView() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                restore(result)
            }
            .alert("Restore", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
    }

    private func backUp() {
        let url = FileManager.default.temporaryDirectory.appending(path: "cinema-backup-\(SGT.day()).json")
        do {
            try personal.backup().write(to: url, options: .atomic)
            Present.share([url])
        } catch {
            message = "Couldn't make the backup (\(error.localizedDescription))."
        }
    }

    private func restore(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let (films, tickets, shows) = try personal.restore(Data(contentsOf: url))
            var parts = ["\(films) film\(films == 1 ? "" : "s")", "\(tickets) ticket\(tickets == 1 ? "" : "s")"]
            if shows > 0 { parts.append("\(shows) exhibition\(shows == 1 ? "" : "s")") }
            message = "Restored \(ListFormatter.localizedString(byJoining: parts))."
        } catch {
            message = error.localizedDescription
        }
    }
}

extension View {
    func backupToolbar() -> some View { modifier(BackupToolbar()) }
}

/// Shown under the personal lists.
struct PrivacyNote: View {
    var body: some View {
        Text("Your lists are kept on this iPhone only, not on the public site. Use \(Image(systemName: "ellipsis.circle")) to back them up.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}
