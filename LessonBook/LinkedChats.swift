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
    @State private var picking = false
    @State private var unavailable = false
    var body: some View {
        Section {
            TextField(channel == .telegram ? "@username, phone or t.me link" : "Phone or wa.me link", text: $address)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Choose from iPhone Contacts", systemImage: "person.crop.circle") { picking = true }
            Button("Open chat in \(channel.rawValue)", systemImage: "arrow.up.forward.app") {
                guard let url = Contact(channel: channel, address: address).chatURL() else { return }
                UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { ok in unavailable = !ok }
            }.disabled(Contact.destination(address, for: channel) == nil)
        } header: { Text("Chat address") }
        footer: {
            Text(channel == .telegram ? "Enter a public username, direct t.me link or international phone number. Phone lookup depends on the recipient’s Telegram privacy settings." : "Use the WhatsApp number with its country code, or paste a direct wa.me link.")
        }
        .sheet(isPresented: $picking) {
            PhonePicker { result in
                if let (name, number) = result { pickedName(name); address = number }
                picking = false
            }
        }
        .alert("Couldn’t open \(channel.rawValue)", isPresented: $unavailable) {
            Button("OK") { }
        } message: { Text("Check that \(channel.rawValue) is installed and signed in on this iPhone, then try the chat again.") }
    }
}

private struct PhonePicker: UIViewControllerRepresentable {
    let finish: ((String, String)?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        picker.predicateForSelectionOfContact = NSPredicate(value: false)
        picker.predicateForSelectionOfProperty = NSPredicate(format: "key == %@", CNContactPhoneNumbersKey)
        return picker
    }
    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}
    final class Coordinator: NSObject, CNContactPickerDelegate {
        let finish: ((String, String)?) -> Void
        init(_ finish: @escaping ((String, String)?) -> Void) { self.finish = finish }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { finish(nil) }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
            guard let number = property.value as? CNPhoneNumber else { finish(nil); return }
            finish((CNContactFormatter.string(from: property.contact, style: .fullName) ?? "", number.stringValue))
        }
    }
}
