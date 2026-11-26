import SwiftUI
import UserNotifications

struct LessonEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var day: Date
    var existing: Lesson?
    var onSave: (Lesson) -> Void
    @State private var child = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var fee = ""
    @State private var savedID: UUID?
    @State private var contact = Contact()
    @State private var confirmingDelete = false
    @State private var initialized = false
    @State private var error: String?

    var parsedFee: Decimal? {
        let sep = Locale.current.decimalSeparator ?? "."
        let raw = fee.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: sep, with: ".")
        guard raw.range(of: #"^[0-9]{1,12}(\.[0-9]{1,3})?$"#, options: .regularExpression) != nil else { return nil }
        let amount = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))
        // Reject fractions below the currency's smallest displayed unit.
        if let amount {
            let rendered = amount.formatted(.currency(code: store.book.currency).locale(Locale(identifier: "en_US")))
            let exact = try? Decimal(rendered, format: .currency(code: store.book.currency).locale(Locale(identifier: "en_US")), lenient: false)
            return exact == amount ? amount : nil
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Lesson") {
                    TextField("Child’s name", text: $child)
                    DatePicker("Starts", selection: Binding(get: { start }, set: { new in
                        let duration = max(60, end.timeIntervalSince(start))
                        start = new
                        end = new.addingTimeInterval(duration)
                    }))
                    DatePicker("Ends", selection: $end)
                    HStack { Text("Fee (\(store.book.currency))"); Spacer()
                        TextField("0", text: $fee).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                }
                Section("Payment contact") {
                    Picker("Contact", selection: $savedID) {
                        Text("New contact").tag(nil as UUID?)
                        ForEach(store.book.contacts.sorted { $0.name < $1.name }) { person in
                            Text("\(person.name) · \(person.address)").tag(Optional(person.id))
                        }
                    }.onChange(of: savedID) { _, id in
                        contact = store.book.contacts.first { $0.id == id } ?? Contact()
                    }
                    TextField("Parent or student name", text: $contact.name)
                    Picker("Send via", selection: Binding(get: { contact.channel }, set: { contact.select($0) })) {
                        ForEach(Channel.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField(contact.channel == .telegram ? "@username, phone or t.me link" : "Phone with country code (+…)", text: $contact.address)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(contact.channel == .telegram ? .asciiCapable : .phonePad)
                    if contact.channel != .messages {
                        NavigationLink("Link a chat") {
                            ChatAddressForm(channel: contact.channel, initial: contact.address) { address, name in
                                contact.address = address
                                if contact.name.isEmpty, let name { contact.name = name }
                            }
                        }
                    }
                    if savedID != nil { Text("Changes to this contact apply to their lessons.").font(.footnote).foregroundStyle(.secondary) }
                }
                if let error { Text(error).foregroundStyle(.red) }
                if existing != nil { Button("Delete lesson", role: .destructive) { confirmingDelete = true } }
            }.navigationTitle(existing == nil ? "Add lesson" : "Edit lesson").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: commit) }
            }
            .onAppear {
                guard !initialized else { return }
                if let existing {
                    child = existing.child; start = existing.start; end = existing.end
                    fee = existing.fee.formatted(.number.grouping(.never))
                    savedID = existing.contactID
                    if let person = store.book.contacts.first(where: { $0.id == savedID }) { contact = person }
                } else {
                    start = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: day) ?? day
                    end = start.addingTimeInterval(3000)
                }
                initialized = true
            }
            .confirmationDialog("Delete this lesson and its payment entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete lesson", role: .destructive) {
                    if store.save({ $0.lessons.removeAll { $0.id == existing?.id } }) { dismiss() }
                }
            }
        }
    }

    private func commit() {
        let name = child.trimmingCharacters(in: .whitespacesAndNewlines)
        contact.name = contact.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !contact.name.isEmpty else { error = "Enter the child and payment contact names."; return }
        guard end > start else { error = "Choose an end time after the start."; return }
        guard let amount = parsedFee, amount > 0 else { error = "Enter a positive fee in \(store.book.currency) using its currency precision."; return }
        guard let address = contact.destination else { error = contact.channel == .telegram ? "Enter a Telegram username, international phone number or direct chat link." : "Enter the full number beginning with + and the country code."; return }
        contact.address = contact.channel == .telegram && !address.hasPrefix("+") ? "@" + address : address
        if let duplicate = store.book.contacts.first(where: { $0.id != contact.id && $0.using(contact.channel)?.destination?.lowercased() == address.lowercased() }) {
            error = "This address belongs to \(duplicate.name). Choose their saved contact to group the lessons."
            return
        }
        let lesson = Lesson(id: existing?.id ?? UUID(), contactID: contact.id, child: name, start: start, end: end, fee: amount, paid: existing?.paid ?? false)
        if store.save({ book in
            if let i = book.contacts.firstIndex(where: { $0.id == contact.id }) { book.contacts[i] = contact } else { book.contacts.append(contact) }
            if let i = book.lessons.firstIndex(where: { $0.id == lesson.id }) { book.lessons[i] = lesson } else { book.lessons.append(lesson) }
        }) { onSave(lesson); dismiss() }
    }
}

struct DraftsView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            List(Channel.allCases) { channel in
                NavigationLink {
                    DraftEditor(channel: channel, initial: store.book.template(channel))
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Label { Text(channel.rawValue) } icon: { ChannelIcon(channel: channel).frame(width: 20, height: 20) }.font(.headline)
                        Text(store.book.template(channel)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }.padding(.vertical, 5)
                }
            }.navigationTitle("Drafts")
        }
    }
}

struct DraftEditor: View {
    let channel: Channel
    @State var text: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    init(channel: Channel, initial: String) { self.channel = channel; _text = State(initialValue: initial) }
    var body: some View {
        Form {
            Section("Reminder template") { TextEditor(text: $text).frame(minHeight: 150) }
            Section {
                ForEach(["{parent}", "{children}", "{lessons}", "{total}"], id: \.self) { token in
                    Button("Insert \(token)") { text += token }
                }
            } footer: { Text("Include {lessons} for the dated lesson list and {total} for the outstanding balance.") }
            Button("Restore default") { text = channel.initialDraft }
        }.navigationTitle(channel.rawValue)
        .toolbar { Button("Save") { if store.save({ $0.drafts[channel.rawValue] = text }) { dismiss() } }
                .disabled(!text.contains("{lessons}") || !text.contains("{total}")) }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    @Environment(\.scenePhase) var phase
    @AppStorage("appearance") private var appearance = Appearance.light
    @State private var denied = false
    var body: some View {
        NavigationStack {
            Form {
                AppearancePreferences()
                Section("Messaging") {
                    NavigationLink("Linked chats") { LinkedChats() }
                }
                Section("Evening review") {
                    Toggle("Evening notification", isOn: Binding(get: { store.book.notificationsEnabled }, set: { value in store.save { $0.notificationsEnabled = value } }))
                    DatePicker("Time", selection: Binding(get: {
                        Calendar.current.date(bySettingHour: store.book.eveningHour, minute: store.book.eveningMinute, second: 0, of: Date()) ?? Date()
                    }, set: { date in store.save { $0.eveningHour = Calendar.current.component(.hour, from: date); $0.eveningMinute = Calendar.current.component(.minute, from: date) } }), displayedComponents: .hourAndMinute)
                    .disabled(!store.book.notificationsEnabled)
                    if denied { Button("Allow notifications in iOS Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } }
                }
                Section {
                    Picker("Currency", selection: Binding(get: { store.book.currency }, set: { value in store.save { $0.currency = value } })) {
                        ForEach(Locale.commonISOCurrencyCodes.sorted(), id: \.self) { Text($0).tag($0) }
                    }.disabled(!store.book.lessons.isEmpty)
                } footer: { Text("Choose the currency before saving your first lesson.") }
            }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .preferredColorScheme(appearance.scheme)
            .task(id: phase) { denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
        }
    }
}
