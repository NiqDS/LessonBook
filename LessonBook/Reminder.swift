import SwiftUI
import MessageUI

struct ReminderView: View {
    let contact: Contact
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    @State private var sms = false
    @State private var error: String?
    @State private var copied = false
    var body: some View {
        let message = store.book.message(for: contact, at: Date())
        NavigationStack {
            Form {
                Section("Recipient") {
                    Label { Text(contact.name) } icon: { ChannelIcon(channel: contact.channel).frame(width: 20, height: 20) }.font(.headline)
                    Text(contact.address).foregroundStyle(.secondary)
                }
                Section("Reminder") {
                    Text(message ?? "This contact has no outstanding lessons.").textSelection(.enabled)
                }
                if let message {
                    Section {
                        Button("Open in \(contact.channel.rawValue)") {
                            if contact.channel == .messages {
                                if MFMessageComposeViewController.canSendText() { sms = true }
                                else { error = "Messages is unavailable on this device. You can copy the reminder below." }
                            } else if let url = contact.chatURL(message: message) {
                                openURL(url) { ok in if !ok { error = "Couldn’t open \(contact.channel.rawValue). You can copy the reminder below." } }
                            }
                        }
                        Button(copied ? "Copied" : "Copy reminder") { UIPasteboard.general.string = message; copied = true }
                    } footer: { Text("Review the recipient and tap Send in \(contact.channel.rawValue).") }
                }
                if let error { Text(error).foregroundStyle(.secondary) }
            }.navigationTitle("Payment reminder").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $sms) {
                MessageComposer(number: contact.destination ?? contact.address, message: message ?? "") { result in
                    sms = false
                    if result == .failed { error = "Messages couldn’t send this reminder. Try again or copy it." }
                }
            }
        }
    }
}

struct MessageComposer: UIViewControllerRepresentable {
    let number: String
    let message: String
    let completion: (MessageComposeResult) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion) }
    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = [number]
        controller.body = message
        controller.messageComposeDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}
    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let completion: (MessageComposeResult) -> Void
        init(_ completion: @escaping (MessageComposeResult) -> Void) { self.completion = completion }
        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) { completion(result) }
    }
}

struct ChannelIcon: View {
    let channel: Channel
    var body: some View {
        if channel == .messages {
            Image(systemName: "message.fill").resizable().scaledToFit().foregroundStyle(Color.forest)
        } else {
            Image(channel == .whatsapp ? "whatsapp" : "telegram")
                .resizable().scaledToFit().foregroundStyle(channel == .whatsapp ? Color.forest : Color.blue)
        }
    }
}

struct ContactReminderButton<Content: View>: View {
    let contact: Contact
    @ViewBuilder var content: () -> Content
    @EnvironmentObject var store: Store
    @Environment(\.openURL) var openURL
    @State private var preview = false
    @State private var sms: String?
    @State private var showSMS = false
    var body: some View {
        Button(action: open) { content() }
            .accessibilityLabel("Prepare \(contact.channel.rawValue) reminder for \(contact.name)")
            .contextMenu { Button("Preview reminder", systemImage: "doc.text.magnifyingglass") { preview = true } }
            .sheet(isPresented: $preview) { ReminderView(contact: contact) }
            .sheet(isPresented: $showSMS) {
                MessageComposer(number: contact.destination ?? contact.address, message: sms ?? "") { result in
                    showSMS = false
                    if result == .failed { store.problem = "Messages couldn’t send this reminder. Press and hold the contact icon to preview or copy it." }
                }
            }
    }

    private func open() {
        guard let text = store.book.message(for: contact, at: Date()) else { return }
        if contact.channel == .messages {
            if MFMessageComposeViewController.canSendText() { sms = text; showSMS = true } else { preview = true }
        } else if let url = contact.chatURL(message: text) {
            // An unavailable messenger must not redirect a private draft to a web page.
            UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { opened in
                if !opened { preview = true }
            }
        } else { preview = true }
    }
}
