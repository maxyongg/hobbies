import SwiftUI
import UIKit

/// ... → Notifications: whether they're on, and which ones this iPhone gets.
struct NotificationsView: View {
    @Environment(Notifications.self) private var notifications
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if notifications.allowed {
                        Label("On", systemImage: "bell.badge.fill")
                    } else if notifications.status == .denied {
                        Button("Turn On in Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    } else {
                        Button("Turn On") { Task { await notifications.askIfUndecided() } }
                    }
                } footer: {
                    if let error = notifications.registrationError {
                        Text("This iPhone couldn't sign up for notifications from the cinema check: \(error)")
                    } else if !Push.available {
                        Text("This build of the app can't get notifications from the cinema check; Want to See ones still come.")
                    }
                }
                Section {
                    Toggle(isOn: binding(.films)) {
                        row("New Films", "When Filmhouse, Shaw or the Asian Film Archive lists a new film.")
                    }
                    Toggle(isOn: binding(.want)) {
                        row("Want to See", "When a film on your list starts showing, comes to another cinema, "
                            + "goes on sale or gets new screenings, and a week before an exhibition on it closes.")
                    }
                    Toggle(isOn: binding(.problems)) {
                        row("Problems with the Cinema Check", "When a cinema's listings can't be read, and the "
                            + "test notification from a check run by hand. For whoever runs the check.")
                    }
                } header: {
                    Text("Notify Me About")
                } footer: {
                    Text("New films come after each check of the cinemas, about twice a day. Want to See is "
                         + "worked out on this iPhone, so your list stays here.")
                }
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await notifications.refreshStatus() }
        }
    }

    private func binding(_ kind: Notifications.Kind) -> Binding<Bool> {
        Binding(get: { notifications.isOn(kind) }, set: { notifications.set(kind, $0) })
    }

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
