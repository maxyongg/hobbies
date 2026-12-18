import PhotosUI
import SwiftUI

/// Add or edit tickets. Only the film, day and time are needed; the rest is optional.
struct TicketEditor: View {
    let draft: TicketDraft
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    /// The film is set (from its page, a poster, the list); else the title field searches.
    @State private var chosen = false
    @State private var date = Date()
    @State private var cinema = ""
    @State private var place = ""
    @State private var seats = ""
    @State private var ref = ""
    @State private var link = ""
    @State private var photo: PhotosPickerItem?
    @State private var newImage: Data?
    @State private var removeImage = false
    @State private var confirmDelete = false
    @State private var started = false
    @FocusState private var titleFocused: Bool

    private var film: Film? { catalog.film(forTitle: title) }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                filmSection
                if let sessions = film?.sessions.filter({ $0.start > SGT.stamp() }), !sessions.isEmpty {
                    screenings(sessions)
                }
                Section("When") {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                }
                Section("Where") {
                    Picker("Cinema", selection: $cinema) {
                        Text("Not Set").tag("")
                        ForEach(cinemaNames, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Branch or hall (optional)", text: $place)
                }
                Section("Details") {
                    TextField("Seats, e.g. F7, F8", text: $seats)
                    TextField("Booking reference", text: $ref)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Link to the e-ticket", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                imageSection
                if draft.ticket != nil {
                    Section {
                        Button("Delete Tickets", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .environment(\.timeZone, SGT.zone)
            .navigationTitle(draft.ticket == nil ? "Add Tickets" : "Edit Tickets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(trimmedTitle.isEmpty)
                }
            }
            .onAppear(perform: start)
            .onChange(of: photo) { _, item in load(item) }
            .confirmationDialog("Delete these tickets?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Tickets", role: .destructive) {
                    if let ticket = draft.ticket { personal.delete(ticket) }
                    dismiss()
                }
            }
        }
        .interactiveDismissDisabled(isEdited)
    }

    // MARK: Sections

    @ViewBuilder
    private var filmSection: some View {
        if chosen, !trimmedTitle.isEmpty {
            Section("Film") {
                HStack(spacing: 12) {
                    PosterImage(urls: posters, cornerRadius: 6).frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        if let film {
                            Text(film.sources.map(catalog.shortName).joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Change Film") {
                    chosen = false
                    titleFocused = true
                }
            }
        } else {
            Section {
                TextField("Film title", text: $title)
                    .autocorrectionDisabled()
                    .focused($titleFocused)
                    .submitLabel(.done)
                ForEach(suggestions) { suggestion in
                    Button {
                        pick(suggestion)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.title).foregroundStyle(.primary)
                            Text(suggestion.sources.map(catalog.shortName).joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Film")
            } footer: {
                Text("Pick from the list, or just type the title.")
            }
        }
    }

    /// Known screenings (Filmhouse, AFA, SFS) fill in the day, time and cinema in one tap.
    private func screenings(_ sessions: [Session]) -> some View {
        let multi = Set(sessions.map(\.source)).count > 1
        let selected = SGT.stamp(date)
        return Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sessions.prefix(30)) { session in
                        let on = session.start == selected && cinema == catalog.name(session.source)
                        Button {
                            choose(session)
                        } label: {
                            VStack(spacing: 1) {
                                Text(SGT.shortDay(session.day)).font(.caption2)
                                Text(SGT.time(session.start)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                if multi { Text(catalog.shortName(session.source)).font(.caption2) }
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? Color.accentColor : Cinemas.color(session.source))
                        .overlay {
                            if on {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.accentColor, lineWidth: 2)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        } header: {
            Text("Your Screening")
        } footer: {
            Text("Tap your screening, or set the day and time below.")
        }
    }

    @ViewBuilder
    private var imageSection: some View {
        Section {
            if let preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 180)
                    .frame(maxWidth: .infinity)
                Button("Remove Screenshot", role: .destructive) {
                    newImage = nil
                    photo = nil
                    removeImage = true
                }
            }
            PhotosPicker(selection: $photo, matching: .images) {
                Label(preview == nil ? "Add a Screenshot" : "Replace Screenshot", systemImage: "photo")
            }
        } header: {
            Text("E-ticket")
        } footer: {
            Text("The e-ticket or its QR code, to show at the door.")
        }
    }

    // MARK: Logic

    private var preview: UIImage? {
        if let newImage { return UIImage(data: newImage) }
        if !removeImage, let ticket = draft.ticket { return personal.image(for: ticket) }
        return nil
    }

    private var posters: [URL] {
        let own = [draft.ticket?.poster, draft.snapshot?.poster].compactMap { $0 }.compactMap { URL(string: $0) }
        return unique((film?.posters ?? []) + own)
    }

    /// Cinemas to pick from: the film's, else every cinema (plus whatever is set now).
    private var cinemaNames: [String] {
        let keys = film.map { $0.sources } ?? catalog.sourceKeys
        return unique(keys.map(catalog.name) + (cinema.isEmpty ? [] : [cinema]))
    }

    /// Titles starting with what was typed first, then a word starting with it, then anywhere.
    private var suggestions: [Film] {
        let q = FilmKey.key(title)
        guard !q.isEmpty, !chosen else { return [] }
        func rank(_ f: Film) -> Int { f.key.hasPrefix(q) ? 0 : f.key.contains(" " + q) ? 1 : 2 }
        return Array(catalog.films.filter { $0.key.contains(q) }
            .sorted { (rank($0), $0.title.count, $0.title) < (rank($1), $1.title.count, $1.title) }
            .prefix(6))
    }

    private var isEdited: Bool {
        guard let ticket = draft.ticket else { return !trimmedTitle.isEmpty && trimmedTitle != draft.snapshot?.title }
        return trimmedTitle != ticket.title || SGT.stamp(date) != ticket.start || newImage != nil || removeImage
    }

    private func start() {
        guard !started else { return }
        started = true
        if let ticket = draft.ticket {
            title = ticket.title
            chosen = true
            date = SGT.date(fromStamp: ticket.start) ?? Date()
            // "Shaw Theatres · Lido" -> cinema "Shaw Theatres", place "Lido"
            let whereText = ticket.cinema ?? ""
            let names = catalog.sourceKeys.map(catalog.name)
            if let known = names.first(where: { whereText == $0 || whereText.hasPrefix($0 + " · ") }) {
                cinema = known
                place = whereText.count > known.count ? String(whereText.dropFirst(known.count + 3)) : ""
            } else {
                place = whereText
            }
            seats = ticket.seats ?? ""
            ref = ticket.ref ?? ""
            link = ticket.link ?? ""
        } else {
            title = draft.snapshot?.title ?? ""
            chosen = !title.isEmpty
            if let film, film.sources.count == 1 { cinema = catalog.name(film.sources[0]) }
            date = SGT.nextHour()
            titleFocused = !chosen
        }
    }

    private func pick(_ suggestion: Film) {
        title = suggestion.title
        chosen = true
        titleFocused = false
        if cinema.isEmpty, suggestion.sources.count == 1 { cinema = catalog.name(suggestion.sources[0]) }
    }

    private func choose(_ session: Session) {
        date = SGT.date(fromStamp: session.start) ?? date
        cinema = catalog.name(session.source)
        place = session.venue ?? ""
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
            newImage = Self.jpeg(image)
            removeImage = false
        }
    }

    /// Screenshots are large; 1600 px on the long side keeps a QR code sharp.
    private static func jpeg(_ image: UIImage, maxSide: CGFloat = 1600) -> Data? {
        let scale = min(1, maxSide / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.88)
    }

    private func save() {
        let name = trimmedTitle
        guard !name.isEmpty else { return }
        let key = FilmKey.key(name)
        // Keep a poster and link for when no cinema lists the film any more.
        let known: WantFilm? = catalog.byKey[key]?.snapshot
            ?? [draft.ticket.map { WantFilm(title: $0.title, poster: $0.poster, url: $0.url) }, draft.snapshot]
            .compactMap { $0 }
            .first { FilmKey.key($0.title) == key }
        let clean = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let ticket = Ticket(
            id: draft.ticket?.id ?? UUID().uuidString.lowercased(),
            title: name,
            start: SGT.stamp(date),
            cinema: [cinema, clean(place)].filter { !$0.isEmpty }.joined(separator: " · "),
            seats: clean(seats), ref: clean(ref), link: clean(link),
            poster: known?.poster, url: known?.url,
            image: draft.ticket?.image ?? false,
            added: draft.ticket?.added ?? ISO.now()
        )
        personal.save(ticket, image: newImage, removeImage: removeImage, isNew: draft.ticket == nil)
        dismiss()
    }
}
