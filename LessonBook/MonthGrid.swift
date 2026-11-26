import SwiftUI

enum CalendarMode: String, CaseIterable { case week = "Week", month = "Month" }

struct MonthGrid: View {
    @Binding var day: Date
    var counts: [Date: Int]
    var countLabel = "lessons"
    @Environment(\.palette) private var palette
    private let cal = Calendar.planner
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Previous month")
                Spacer()
                Text(day, format: .dateTime.month(.wide).year()).font(.title3.bold())
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.accessibilityLabel("Next month")
            }.foregroundStyle(palette.tint)
            LazyVGrid(columns: columns, spacing: 3) {
                let weekdays = cal.daysOfWeek(containing: day)
                ForEach(weekdays.indices, id: \.self) { index in
                    Text(weekdays[index], format: .dateTime.weekday(.abbreviated)).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(cal.monthGrid(containing: day), id: \.self) { date in
                    let selected = cal.isDate(date, inSameDayAs: day)
                    let number = counts[date, default: 0]
                    Button { day = date } label: {
                        VStack(spacing: 2) {
                            Text(date, format: .dateTime.day()).font(.body.weight(selected ? .bold : .regular))
                            Text(number > 0 ? "\(number)" : " ").font(.caption2.bold())
                                .padding(.horizontal, 4)
                                .background(number > 0 ? Color.primary.opacity(0.09) : .clear, in: Capsule())
                        }.frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? Color.white : cal.isDate(date, equalTo: day, toGranularity: .month) ? .primary : .secondary)
                        .background(selected ? palette.fill : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(number) \(countLabel)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }.padding(.horizontal, 12).padding(.bottom, 12)
    }

    private func move(_ offset: Int) {
        if let next = cal.date(byAdding: .month, value: offset, to: day) { day = next }
    }
}
