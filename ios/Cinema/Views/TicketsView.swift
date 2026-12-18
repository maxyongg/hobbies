import EventKit
import EventKitUI
import SwiftUI

/// Your tickets: upcoming by day, past ones folded away.
struct TicketsView: View {
    @Environment(Personal.self) private var personal
    @Environment(Router.self) private var router
    @Environment(Catalog.self) private var catalog
    @State private var query = ""
    @State private var showPast = false

    var body: some View {
        SplitTab(tab: .tickets, placeholder: .ticket) {
            let upcoming = personal.upcoming().filter { catalog.matches($0.title, query) }
            let past = personal.past().filter { catalog.matches($0.title, query) }
            List {
                ForEach(groupByDay(upcoming) { $0.day }) { day in
                    Section(SGT.shortDay(day.day)) {
                        ForEach(day.entries) { ticket in
                            PickLink(pick: .ticket(ticket.id)) { TicketRow(ticket: ticket) }
                                .swipeActions { delete(ticket) }
                        }
                    }
                }
                if upcoming.isEmpty, !past.isEmpty, query.isEmpty {
                    Section {
                        Text("No upcoming tickets.").foregroundStyle(.secondary)
                    }
                }
                if !past.isEmpty {
                    Section {
                        DisclosureGroup("Past Tickets (\(past.count))", isExpanded: $showPast) {
                            ForEach(past) { ticket in
                                PickLink(pick: .ticket(ticket.id)) { TicketRow(ticket: ticket, showDay: true) }
                                    .swipeActions { delete(ticket) }
                            }
                        }
                    }
                }
                if !personal.tickets.isEmpty {
                    Section { } footer: { PrivacyNote() }
                }
            }
            .overlay {
                if personal.tickets.isEmpty {
                    ContentUnavailableView {
                        Label("No Tickets", systemImage: "ticket")
                    } description: {
                        Text("After you book, add your tickets here to keep the time, seats, booking reference and e-ticket together.")
                    } actions: {
                        Button("Add Tickets") { router.editor = TicketDraft() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if upcoming.isEmpty, past.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Tickets")
            .searchable(text: $query, prompt: "Search tickets")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.editor = TicketDraft()
                    } label: {
                        Label("Add Tickets", systemImage: "plus")
                    }
                }
            }
            .backupToolbar()
        }
    }

    private func delete(_ ticket: Ticket) -> some View {
        Button(role: .destructive) {
            personal.delete(ticket)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

struct TicketRow: View {
    let ticket: Ticket
    /// Upcoming tickets sit under their day already; elsewhere say which day.
    var showDay = false
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal

    var body: some View {
        HStack(spacing: 12) {
            PosterImage(urls: posters(ticket, catalog), cornerRadius: 6)
                .frame(width: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(ticket.title).font(.headline).lineLimit(2)
                Text(showDay ? "\(day) · \(SGT.time(ticket.start))" : SGT.time(ticket.start))
                    .font(.subheadline.weight(.medium))
                if let cinema = ticket.cinema, !cinema.isEmpty {
                    Text(cinema).font(.caption).foregroundStyle(.secondary)
                }
                if let info = details(ticket) {
                    Text(info).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if ticket.image == true {
                Image(systemName: "qrcode").foregroundStyle(.secondary).accessibilityLabel("E-ticket saved")
            }
        }
    }

    private var day: String {
        personal.isPast(ticket) ? SGT.pastDay(ticket.day) : SGT.shortDay(ticket.day)
    }
}

/// "Seats F7, F8 · Ref ABC123"
private func details(_ ticket: Ticket) -> String? {
    let parts = [ticket.seats.flatMap { $0.isEmpty ? nil : "Seats \($0)" },
                 ticket.ref.flatMap { $0.isEmpty ? nil : "Ref \($0)" }].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

/// The ticket's own poster, then the film's posters if a cinema still lists it.
@MainActor
private func posters(_ ticket: Ticket, _ catalog: Catalog) -> [URL] {
    let own = [ticket.poster].compactMap { $0 }.compactMap { URL(string: $0) }
    return unique(own + (catalog.film(forTitle: ticket.title)?.posters ?? []))
}

struct TicketDetailView: View {
    let id: String
    @Environment(Catalog.self) private var catalog
    @Environment(Personal.self) private var personal
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var showImage = false
    @State private var addToCalendar = false
    @State private var confirmDelete = false

    var body: some View {
        if let ticket = personal.tickets.first(where: { $0.id == id }) {
            let film = catalog.film(forTitle: ticket.title)
            let image = personal.image(for: ticket)
            List {
                Section {
                    HStack(alignment: .top, spacing: 14) {
                        PosterImage(urls: posters(ticket, catalog), cornerRadius: 8)
                            .frame(width: 84)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(ticket.title).font(.title3.bold())
                            Text(personal.isPast(ticket) ? SGT.pastDay(ticket.day) : SGT.shortDay(ticket.day))
                                .font(.headline)
                            Text(SGT.time(ticket.start))
                                .font(.largeTitle.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    if let cinema = ticket.cinema, !cinema.isEmpty { LabeledContent("Cinema", value: cinema) }
                    if let seats = ticket.seats, !seats.isEmpty { LabeledContent("Seats", value: seats) }
                    if let ref = ticket.ref, !ref.isEmpty {
                        LabeledContent("Booking Ref") { Text(ref).textSelection(.enabled).monospaced() }
                    }
                    if let runtime = film?.rating?.runtime { LabeledContent("Runtime", value: Fmt.duration(runtime)) }
                }
                if let image {
                    Section("E-ticket") {
                        Button {
                            showImage = true
                        } label: {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 240)
                                .frame(maxWidth: .infinity)
                        }
                        .accessibilityLabel("Show the e-ticket full screen")
                    }
                }
                Section {
                    if let link = ticket.link, !link.isEmpty {
                        Button { Browser.open(link) } label: { Label("Open E-ticket", systemImage: "qrcode") }
                    }
                    if !personal.isPast(ticket) {
                        Button { addToCalendar = true } label: { Label("Add to Calendar", systemImage: "calendar.badge.plus") }
                    }
                    if let film {
                        NavigationLink(value: FilmRoute(key: film.key)) { Label("Film Details", systemImage: "film") }
                    }
                }
                Section {
                    Button("Delete Tickets", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Tickets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { router.editor = TicketDraft(ticket: ticket) }
                }
            }
            .fullScreenCover(isPresented: $showImage) {
                if let image { TicketImageView(image: image) }
            }
            .sheet(isPresented: $addToCalendar) {
                EventEditor(ticket: ticket, minutes: film?.rating?.runtime) { addToCalendar = false }
                    .ignoresSafeArea()
            }
            .task(id: router.eticket) {
                // Opened from the widget: straight to the e-ticket, as at the cinema door.
                guard router.eticket == id else { return }
                router.eticket = nil
                guard image != nil else { return }
                try? await Task.sleep(for: .milliseconds(400))
                showImage = true
            }
            .confirmationDialog("Delete your tickets for \(ticket.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Tickets", role: .destructive) {
                    personal.delete(ticket)
                    dismiss()
                }
            }
        } else {
            ContentUnavailableView("No Tickets", systemImage: "ticket", description: Text("These tickets were deleted."))
        }
    }
}

/// The e-ticket on white, full screen and at full brightness, for scanning at the door.
private struct TicketImageView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var brightness: CGFloat?

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            Image(uiImage: image).resizable().scaledToFit().padding()
        }
        .overlay(alignment: .bottom) {
            Text("Tap to close").font(.footnote).foregroundStyle(.gray).padding()
        }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .statusBarHidden()
        .onAppear {
            if let screen = Present.screen {
                brightness = screen.brightness
                screen.brightness = 1
            }
        }
        .onDisappear {
            if let brightness { Present.screen?.brightness = brightness }
        }
    }
}

/// The system's own "add event" sheet, filled in. It needs no calendar permission.
private struct EventEditor: UIViewControllerRepresentable {
    let ticket: Ticket
    let minutes: Int?
    let onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        let start = SGT.date(fromStamp: ticket.start) ?? Date()
        event.title = ticket.title
        event.startDate = start
        // The runtime plus 20 minutes of trailers; 2 hours when it isn't known.
        event.endDate = start.addingTimeInterval(TimeInterval(((minutes ?? 100) + 20) * 60))
        event.timeZone = SGT.zone
        if let cinema = ticket.cinema, !cinema.isEmpty { event.location = cinema }
        let notes = [ticket.seats.flatMap { $0.isEmpty ? nil : "Seats: \($0)" },
                     ticket.ref.flatMap { $0.isEmpty ? nil : "Booking ref: \($0)" },
                     ticket.link.flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }
        if !notes.isEmpty { event.notes = notes.joined(separator: "\n") }
        if let link = ticket.link, let url = URL(string: link), url.scheme?.hasPrefix("http") == true { event.url = url }
        event.addAlarm(EKAlarm(relativeOffset: -3600))
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            onDone()
        }
    }
}
