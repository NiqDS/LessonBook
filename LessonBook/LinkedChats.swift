import SwiftUI
import ContactsUI

struct LinkedChats: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        List {
            Section {
                ForEach([Channel.whatsapp, .telegram]) { channel in
                    NavigationLink {
                        ChatLinkEditor(service: channel)
                    } label: {
                        Label { Text("Link \(channel.rawValue) chat") } icon: {
                            ChannelIcon(channel: channel).frame(width: 22, height: 22)
                        }
                    }
                }
            } footer: {
                Text("Choose a recipient for each chat. Open the chat to check it in your signed-in messaging app.")
            }
            ForEach(store.book.contacts.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { person in
                let channels = [Channel.whatsapp, .telegram].filter { person.address(for: $0) != nil }
                if !channels.isEmpty {
                    Section(person.name) {
                        ForEach(channels) { service in
                            NavigationLink {
                                ChatLinkEditor(service: service, recipient: person)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(service.rawValue)
                                    Text(person.address(for: service) ?? "").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }.navigationTitle("Linked chats").navigationBarTitleDisplayMode(.inline)
    }
}

struct ChatLinkEditor: View {
    let service: Channel
    let recipient: Contact?
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var recipientID: UUID?
    @State private var name: String
    @State private var value: String
    @State private var preferred: Bool
    @State private var error: String?

    init(service: Channel, recipient: Contact? = nil) {
        self.service = service
        self.recipient = recipient
        _recipientID = State(initialValue: recipient?.id)
        _name = State(initialValue: recipient?.name ?? "")
        _value = State(initialValue: recipient?.address(for: service) ?? "")
        _preferred = State(initialValue: recipient == nil || recipient?.channel == service)
    }

    var body: some View {
        Form {
            Section("Recipient") {
                if recipient == nil && !store.book.contacts.isEmpty {
                    Picker("Lesson Book contact", selection: $recipientID) {
                        Text("New contact").tag(nil as UUID?)
                        ForEach(store.book.contacts.sorted { $0.name < $1.name }) { contact in
                            Text("\(contact.name) · \(contact.address)").tag(Optional(contact.id))
                        }
                    }.onChange(of: recipientID) { _, id in
                        let person = store.book.contacts.first { $0.id == id }
                        name = person?.name ?? ""
                        value = person?.address(for: service) ?? ""
                        preferred = person == nil || person?.channel == service
                        error = nil
                    }
                }
                if recipientID == nil { TextField("Parent or student name", text: $name) }
                else { Text(name) }
            }
            ChatAddressFields(channel: service, address: $value) { picked in
                if recipientID == nil && name.isEmpty { name = picked }
            }
            if let id = recipientID, let person = store.book.contacts.first(where: { $0.id == id }), person.channel != service {
                Toggle("Use for payment reminders", isOn: $preferred)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }.navigationTitle(service.rawValue).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Save link", action: save).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || Contact.destination(value, for: service) == nil) }
    }

    private func save() {
        guard let normalized = Contact.destination(value, for: service) else { return }
        var person = store.book.contacts.first { $0.id == recipientID } ?? Contact(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        if let other = store.book.contacts.first(where: { $0.id != person.id && $0.using(service)?.destination?.lowercased() == normalized.lowercased() }) {
            error = "This chat is already linked to \(other.name). Choose their saved contact."
            return
        }
        let display = service == .telegram && !normalized.hasPrefix("+") ? "@" + normalized : normalized
        person.link(display, service: service, preferred: preferred || recipientID == nil)
        if store.save({ book in
            if let i = book.contacts.firstIndex(where: { $0.id == person.id }) { book.contacts[i] = person }
            else { book.contacts.append(person) }
        }) { dismiss() }
    }
}

struct ChatAddressForm: View {
    let channel: Channel
    let apply: (String, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address: String
    @State private var name: String?
    init(channel: Channel, initial: String, apply: @escaping (String, String?) -> Void) {
        self.channel = channel
        self.apply = apply
        _address = State(initialValue: initial)
    }
    var body: some View {
        Form { ChatAddressFields(channel: channel, address: $address) { name = $0 } }
            .navigationTitle("Link \(channel.rawValue)").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Use chat") { apply(address, name); dismiss() }.disabled(Contact.destination(address, for: channel) == nil) }
    }
}

private struct ChatAddressFields: View {
    let channel: Channel
    @Binding var address: String
    let pickedName: (String) -> Void
    @State private var unavailable = false
    @State private var pendingContact: PickedContact?
    var body: some View {
        Section {
            TextField(channel == .telegram ? "@username, phone or t.me link" : "Phone or wa.me link", text: $address)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            PhonePickerButton { contact in
                if contact.numbers.count == 1, let number = contact.numbers.first {
                    use(number, from: contact)
                } else {
                    pendingContact = contact
                }
            }.frame(minHeight: 44)
            if let contact = pendingContact {
                Text("Choose a number for \(contact.name)").font(.subheadline)
                ForEach(contact.numbers) { number in
                    Button { use(number, from: contact) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(number.label).font(.caption).foregroundStyle(.secondary)
                            Text(number.value)
                        }
                    }
                }
                Button("Cancel number selection") { pendingContact = nil }
            }
            Button("Open chat in \(channel.rawValue)", systemImage: "arrow.up.forward.app") {
                guard let url = Contact(channel: channel, address: address).chatURL() else { return }
                UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { ok in unavailable = !ok }
            }.disabled(Contact.destination(address, for: channel) == nil)
        } header: { Text("Chat address") }
        footer: {
            Text(channel == .telegram ? "Enter a public username, direct t.me link or international phone number. Phone lookup depends on the recipient’s Telegram privacy settings." : "Use the WhatsApp number with its country code, or paste a direct wa.me link.")
        }
        .alert("Couldn’t open \(channel.rawValue)", isPresented: $unavailable) {
            Button("OK") { }
        } message: { Text("Check that \(channel.rawValue) is installed and signed in on this iPhone, then try the chat again.") }
    }

    private func use(_ number: PickedContact.Number, from contact: PickedContact) {
        pickedName(contact.name)
        address = number.value
        pendingContact = nil
    }
}

private struct PickedContact {
    struct Number: Identifiable {
        let id: String
        let label: String
        let value: String
    }
    let name: String
    let numbers: [Number]
}

// ContactsUI owns presentation and dismissal of its remote picker. Present it
// from the tapped row's controller, including when the editor is already in a sheet.
private struct PhonePickerButton: UIViewControllerRepresentable {
    let onPick: (PickedContact) -> Void

    func makeUIViewController(context: Context) -> Presenter { Presenter() }

    func updateUIViewController(_ controller: Presenter, context: Context) {
        controller.onPick = onPick
    }

    final class Presenter: UIViewController, CNContactPickerDelegate {
        var onPick: ((PickedContact) -> Void)?

        override func loadView() {
            let button = UIButton(type: .system)
            var style = UIButton.Configuration.plain()
            style.title = "Choose from iPhone Contacts"
            style.image = UIImage(systemName: "person.crop.circle")
            style.imagePadding = 8
            style.contentInsets = .zero
            button.configuration = style
            button.contentHorizontalAlignment = .leading
            button.addTarget(self, action: #selector(openContacts), for: .touchUpInside)
            view = button
        }

        @objc private func openContacts() {
            guard presentedViewController == nil, view.window != nil else { return }
            let picker = CNContactPickerViewController()
            picker.delegate = self
            picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
            picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
            picker.predicateForSelectionOfContact = NSPredicate(value: true)
            present(picker, animated: true)
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            guard contact.isKeyAvailable(CNContactPhoneNumbersKey) else { return }
            let numbers = contact.phoneNumbers.map { phone in
                PickedContact.Number(id: phone.identifier,
                                     label: phone.label.map { CNLabeledValue<CNPhoneNumber>.localizedString(forLabel: $0) } ?? "Phone",
                                     value: phone.value.stringValue)
            }
            guard !numbers.isEmpty else { return }
            let descriptor = CNContactFormatter.descriptorForRequiredKeys(for: .fullName)
            let name = contact.areKeysAvailable([descriptor]) ? CNContactFormatter.string(from: contact, style: .fullName) : nil
            onPick?(PickedContact(name: name ?? "", numbers: numbers))
        }
    }
}
