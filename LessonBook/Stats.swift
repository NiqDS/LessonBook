import SwiftUI

enum Period: String, CaseIterable {
    case day = "Day", week = "Week", month = "Month"
    var component: Calendar.Component {
        switch self { case .day: .day; case .week: .weekOfYear; case .month: .month }
    }
}

struct StatsView: View {
    let now: Date
    @EnvironmentObject var store: Store
    @State private var period = Period.week
    @State private var day = Date()
    @State private var detail: Lesson?
    private let cal = Calendar.planner

    var body: some View {
        let range = cal.dateInterval(of: period.component, for: day)
        let entries = store.book.lessons.filter { entry in
            guard let range else { return false }
            return entry.start >= range.start && entry.start < range.end && (entry.paid || entry.end <= now)
        }
        let unpaid = store.book.lessons.filter { $0.outstanding(at: now) }
        let daily = unpaid.filter { cal.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
        NavigationStack {
            List {
                Section {
                    Picker("Period", selection: $period) { ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    DatePicker("Period containing", selection: $day, displayedComponents: .date)
                    summary("Paid", entries.filter(\.paid))
                    summary("Unpaid", entries.filter { !$0.paid })
                }
                Section("Unpaid lessons by day") {
                    if period == .month {
                        MonthGrid(day: $day, counts: Dictionary(grouping: unpaid) { cal.startOfDay(for: $0.start) }.mapValues(\.count), countLabel: "unpaid lessons").listRowInsets(EdgeInsets())
                    } else {
                        WeekStrip(day: $day, count: { date in unpaid.filter { cal.isDate($0.start, inSameDayAs: date) }.count }, countLabel: "unpaid lessons").listRowInsets(EdgeInsets())
                    }
                }
                Section(day.formatted(.dateTime.weekday(.wide).month().day())) {
                    if daily.isEmpty { Text("No unpaid lessons").foregroundStyle(.secondary) }
                    ForEach(daily) { lesson in
                        Button { detail = lesson } label: {
                            HStack { VStack(alignment: .leading) { Text(lesson.child).foregroundStyle(.primary); Text(lesson.start, style: .time).font(.caption) }; Spacer(); Text(store.book.price(lesson.fee)) }
                        }
                    }
                }
            }.navigationTitle("Stats")
            .sheet(item: $detail) { record in
                NavigationStack { ScrollView { LessonDetails(id: record.id, now: now).padding(22) }
                    .navigationTitle(record.start.formatted(date: .abbreviated, time: .omitted)).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { detail = nil } }
                }
            }
        }
    }
    private func summary(_ name: String, _ entries: [Lesson]) -> some View {
        HStack {
            Text(name).font(.headline)
            Text("× \(entries.count)").font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(store.book.price(entries.reduce(0) { $0 + $1.fee })).monospacedDigit()
        }
    }
}

struct OutstandingView: View {
    let now: Date
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        let families = store.book.contacts.filter { !store.book.outstanding(for: $0.id, at: now).isEmpty }.sorted { $0.name < $1.name }
        NavigationStack {
            List {
                ForEach(families) { contact in
                    let entries = store.book.outstanding(for: contact.id, at: now)
                    Section {
                        ForEach(entries) { lesson in
                            Toggle(isOn: Binding(get: { lesson.paid }, set: { value in store.save { book in
                                if let i = book.lessons.firstIndex(where: { $0.id == lesson.id }) { book.lessons[i].paid = value }
                            } })) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(lesson.child).font(.headline)
                                    Text("\(lesson.start.formatted(date: .abbreviated, time: .omitted)) · \(store.book.price(lesson.fee))").font(.caption)
                                }
                            }.accessibilityLabel("Paid for \(lesson.child) on \(lesson.start.formatted(date: .abbreviated, time: .omitted))")
                        }
                        ContactReminderButton(contact: contact) {
                            Label { Text("Remind · \(store.book.price(entries.reduce(0) { $0 + $1.fee }))") } icon: { ChannelIcon(channel: contact.channel).frame(width: 20, height: 20) }
                        }
                    } header: { Text(contact.name) }
                }
            }.overlay { if families.isEmpty { ContentUnavailableView("All caught up", systemImage: "checkmark.circle", description: Text("Completed unpaid lessons will appear here.")) } }
            .navigationTitle("Unpaid lessons").toolbar { Button("Done") { dismiss() } }
        }
    }
}
