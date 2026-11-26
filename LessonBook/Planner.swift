import SwiftUI

struct WeekStrip: View {
    @Binding var day: Date
    var count: (Date) -> Int
    var countLabel = "lessons"
    let calendar = Calendar.planner
    func move(_ weeks: Int) { day = calendar.date(byAdding: .weekOfYear, value: weeks, to: day) ?? day }
    var body: some View {
        let days = calendar.daysOfWeek(containing: day)
        VStack(spacing: 14) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 40, height: 44) }.accessibilityLabel("Previous week")
                Spacer()
                Text((days.first ?? day)..<(days.last ?? day), format: .interval.day().month(.abbreviated)).font(.title3.bold())
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 40, height: 44) }.accessibilityLabel("Next week")
            }.foregroundStyle(Color.forest)
            HStack(spacing: 3) {
                ForEach(days, id: \.self) { date in
                    let selected = calendar.isDate(day, inSameDayAs: date)
                    let number = count(date)
                    Button { day = date } label: {
                        VStack(spacing: 5) {
                            Text(date, format: .dateTime.weekday(.abbreviated)).font(.caption)
                            Text(date, format: .dateTime.day()).font(.title3.weight(.semibold))
                            Text("\(number)").font(.caption2.weight(.semibold)).monospacedDigit()
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(.primary.opacity(0.08), in: Capsule())
                        }.frame(maxWidth: .infinity).padding(.vertical, 9)
                        .foregroundStyle(selected ? Color.white : .primary)
                        .background(selected ? Color(red: 0.02, green: 0.29, blue: 0.15) : .clear, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                    .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(number) \(countLabel)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }.padding(.horizontal, 12).padding(.bottom, 12)
    }
}

struct Planner: View {
    let now: Date
    @Binding var showUnpaid: Bool
    @EnvironmentObject var store: Store
    @State private var day = Date()
    @State private var selected: UUID?
    @State private var adding = false
    @State private var settings = false
    @State private var jumping = false
    var body: some View {
        let cal = Calendar.planner
        let daily = store.book.lessons.filter { cal.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
        let current = daily.first { $0.id == selected } ?? daily.first
        NavigationStack {
            ScrollView {
                WeekStrip(day: $day) { d in store.book.lessons.filter { cal.isDate($0.start, inSameDayAs: d) }.count }
                Divider()
                if daily.isEmpty {
                    ContentUnavailableView {
                        Label("No lessons scheduled", systemImage: "calendar")
                    } description: {
                        Text(day, format: .dateTime.weekday(.wide).month(.wide).day())
                    } actions: {
                        Button("Add a lesson") { adding = true }.buttonStyle(.borderedProminent)
                    }.padding(.top, 28)
                } else {
                    VStack(spacing: 7) {
                        ForEach(daily) { lesson in
                            Button { selected = lesson.id } label: {
                                HStack {
                                    Text(lesson.start, format: .dateTime.hour().minute()).font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.primary).frame(minWidth: 64, alignment: .trailing)
                                    HStack {
                                        Text(lesson.child).font(.headline)
                                        Spacer()
                                        if lesson.paid { Image(systemName: "checkmark.circle").accessibilityLabel("Paid") }
                                        else if current?.id == lesson.id { Image(systemName: "chevron.down").font(.caption) }
                                    }.padding(12).foregroundStyle(Color.forest)
                                    .background(Color.forest.opacity(current?.id == lesson.id ? 0.15 : 0.06), in: RoundedRectangle(cornerRadius: 10))
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding(16)
                    Divider()
                    if let current {
                        VStack(alignment: .leading, spacing: 15) {
                            Text(day, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            LessonDetails(id: current.id, now: now)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }
                }
            }.navigationTitle("Calendar").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Today", systemImage: "calendar") { day = now }
                        Button("Go to date", systemImage: "calendar.badge.clock") { jumping = true }
                        Button("All unpaid lessons", systemImage: "tray") { showUnpaid = true }
                        Button("Settings", systemImage: "gearshape") { settings = true }
                    } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Calendar options")
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Add lesson", systemImage: "plus") { adding = true } }
            }
            .sheet(isPresented: $adding) {
                LessonEditor(day: day) { lesson in day = lesson.start; selected = lesson.id }
            }
            .sheet(isPresented: $settings) { SettingsView() }
            .sheet(isPresented: $jumping) {
                VStack { DatePicker("Go to date", selection: $day, displayedComponents: .date).datePickerStyle(.graphical)
                    Button("Done") { jumping = false }.buttonStyle(.borderedProminent) }.padding().presentationDetents([.medium, .large])
            }
        }
    }
}

struct LessonDetails: View {
    let id: UUID
    let now: Date
    @EnvironmentObject var store: Store
    @State private var editing = false

    var body: some View {
        if let lesson = store.book.lessons.first(where: { $0.id == id }),
           let contact = store.book.contacts.first(where: { $0.id == lesson.contactID }) {
            VStack(alignment: .leading, spacing: 14) {
                Text(lesson.child).font(.largeTitle.bold())
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(contact.name).font(.subheadline.weight(.semibold))
                        Text(contact.address).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if lesson.outstanding(at: now) {
                        ContactReminderButton(contact: contact) {
                            ChannelIcon(channel: contact.channel).frame(width: 29, height: 29).frame(width: 48, height: 48)
                        }
                    }
                }
                Toggle("Paid", isOn: Binding(get: { lesson.paid }, set: { value in
                    store.save { book in
                        if let index = book.lessons.firstIndex(where: { $0.id == id }) { book.lessons[index].paid = value }
                    }
                }))
                Divider()
                Label(lesson.start.formatted(date: .omitted, time: .shortened) + " – " + lesson.end.formatted(date: Calendar.current.isDate(lesson.start, inSameDayAs: lesson.end) ? .omitted : .abbreviated, time: .shortened), systemImage: "clock")
                Label(store.book.price(lesson.fee), systemImage: "creditcard")
                Button("Edit lesson") { editing = true }.padding(.top, 2)
            }
            .sheet(isPresented: $editing) { LessonEditor(day: lesson.start, existing: lesson) { _ in } }
        }
    }
}
