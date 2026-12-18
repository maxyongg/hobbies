import SwiftUI
import UIKit

/// ... → Notifications: whether they're on, what sends them, and this iPhone's push address,
/// which the scheduled run needs for new-film notifications (the APNS_TOKENS secret).
struct NotificationsView: View {
    @Environment(Notifications.self) private var notifications
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var copied = false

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
                    Text("New films at Filmhouse, Shaw and the Asian Film Archive, after each check of the cinemas. "
                         + "And for films on your Want to See list: when one is showing, goes on sale or gets new "
                         + "screenings, worked out on this iPhone.")
                }
                Section {
                    if let token = notifications.token {
                        Text(token)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = token
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                    } else {
                        Text(notifications.tokenError ?? "Waiting for Apple…")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("This iPhone's Push Address")
                } footer: {
                    Text("New-film notifications go to the addresses in the repository's APNS_TOKENS secret. "
                         + "This one changes if the app is deleted and installed again.")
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
}
